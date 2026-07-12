# Cloudflare Workers Setup Guide

Step-by-step guide to deploy your IndieFeedback worker.

## Prerequisites

- Node.js 16+ installed
- Cloudflare account (free tier is fine)
- GitHub Personal Access Token

## Step 1: Install Dependencies

```bash
cd Sources/Worker
npm install

# Create your config from the template
cp wrangler.toml.example wrangler.toml
```

## Step 2: Login to Cloudflare

```bash
npx wrangler login
```

This will open your browser to authorize Wrangler CLI.

## Step 3: Get Your Account ID

1. Visit [Cloudflare Dashboard](https://dash.cloudflare.com)
2. Select "Workers & Pages" from sidebar
3. Copy your Account ID from the right sidebar
4. Update `wrangler.toml`:

```toml
account_id = "your-account-id-here"
```

## Step 4: Create KV Namespace

KV (Key-Value) store is used for caching and rate limiting.

```bash
# Create production namespace
npx wrangler kv:namespace create "FEEDBACK_CACHE"

# Create preview namespace (for development)
npx wrangler kv:namespace create "FEEDBACK_CACHE" --preview
```

You'll get output like:
```
Created namespace with id "abc123..."
```

Update `wrangler.toml` with the IDs:

```toml
[[kv_namespaces]]
binding = "FEEDBACK_CACHE"
id = "abc123..."  # Use the ID from above
preview_id = "xyz789..."  # Use the preview ID
```

## Step 5: Set Up GitHub Credentials

Choose **one** of these two modes.

### Option A: GitHub App (recommended)

A GitHub App's private key never expires — the worker mints its own
short-lived tokens from it, so you never renew anything. The credential
can also only touch issues on repos where you install the App.

1. Visit [GitHub Settings → Developer settings → GitHub Apps](https://github.com/settings/apps) → "New GitHub App"
2. Name: "IndieFeedback Worker" (any unique name works); Homepage URL: your repo URL
3. Uncheck **Webhook → Active** (not needed)
4. Permissions → Repository permissions → **Issues: Read and write**
5. "Where can this GitHub App be installed?" → **Only on this account**
6. Create the App, note its **App ID** (shown at the top of its settings page)
7. Scroll to **Private keys** → "Generate a private key" — a `.pem` file downloads
8. Convert the key to PKCS#8 (required by the worker's WebCrypto signer):
   ```bash
   openssl pkcs8 -topk8 -inform PEM -outform PEM -nocrypt \
     -in ~/Downloads/your-app.*.private-key.pem -out app-pkcs8.pem
   ```
9. Install the App: App settings → **Install App** → choose your account →
   select your feedback repo(s)
10. Set the secrets:
    ```bash
    npx wrangler secret put GITHUB_APP_ID
    # Enter the App ID number

    npx wrangler secret put GITHUB_APP_PRIVATE_KEY < app-pkcs8.pem

    # Then delete the local key files
    rm app-pkcs8.pem ~/Downloads/your-app.*.private-key.pem
    ```

### Option B: Personal Access Token (simpler)

1. Visit [GitHub Settings → Developer Settings → Personal Access Tokens](https://github.com/settings/tokens)
2. Click "Generate new token" → "Generate new token (classic)"
3. Give it a name: "IndieFeedback Worker"; Expiration: **No expiration** (or set a renewal reminder)
4. Select scopes: ✅ `repo` (if private repo) or `public_repo` (if public)
5. Click "Generate token" and **copy it immediately** (you won't see it again!)
6. Set the secret:
   ```bash
   npx wrangler secret put GITHUB_TOKEN
   # Paste your token when prompted
   ```

> Tip: classic tokens grant access to *all* your repos. For a smaller blast
> radius, create the token on a machine account that only collaborates on
> your feedback repos — or use Option A, which has neither problem.

## Step 6: Optional Secrets and Multi-App Setup

```bash
# Optional: require a shared secret from your apps
npx wrangler secret put API_SECRET
# Enter a random string (e.g., generated with: openssl rand -base64 32)
# Your apps pass it via IndieFeedbackView(..., apiSecret: "...")
```

To serve several apps from this single worker, map app IDs to repos in
`wrangler.toml`:

```toml
APPS = '{"myapp": {"owner": "you", "repo": "MyApp"}, "otherapp": {"owner": "you", "repo": "OtherApp"}}'
```

Each app then passes its ID from Swift: `IndieFeedbackView(workerURL: ..., appID: "myapp")`.
Requests without an app ID fall back to `REPO_OWNER`/`REPO_NAME`.
With GitHub App auth, just install the App on every feedback repo.

## Step 7: Test Locally

```bash
npm run dev
```

Visit http://localhost:8787/health - you should see:
```json
{
  "status": "ok",
  "version": "1.0.0",
  "timestamp": "2024-01-01T00:00:00.000Z"
}
```

Test creating an issue:
```bash
curl -X POST http://localhost:8787/feedback/submit \
  -H "Content-Type: application/json" \
  -d '{
    "deviceID": "test-device-123",
    "type": "feature",
    "title": "Test feedback from local dev",
    "description": "Testing the worker locally",
    "metadata": {
      "appVersion": "1.0.0",
      "iosVersion": "17.0",
      "deviceModel": "iPhone Simulator"
    }
  }'
```

Check your GitHub repository - you should see a new issue!

## Step 8: Deploy to Production

```bash
# Deploy
npm run deploy:production

# You'll get a URL like:
# https://your-app-feedback-prod.your-subdomain.workers.dev
```

**Save this URL** - you'll use it in your iOS app!

## Step 9: Test Production Deployment

```bash
curl https://your-app-feedback-prod.your-subdomain.workers.dev/health
```

## Step 10: Set Up GitHub Repository

### Create Labels

In your GitHub repository, create these labels:

1. `user-feedback` (color: #0E8A16) - For all app submissions
2. `bug` (color: #D73A4A) - For bug reports
3. `enhancement` (color: #A2EEEF) - For feature requests
4. `status: planned` (color: #FBCA04) - Planned for implementation
5. `status: in-progress` (color: #1D76DB) - Currently being worked on
6. `status: completed` (color: #0E8A16) - Implemented
7. `status: released` (color: #5319E7) - Released to users

### Create Issue Template (Optional)

Create `.github/ISSUE_TEMPLATE/feedback.md`:

```markdown
---
name: User Feedback
about: Feedback submitted via the app
title: ''
labels: 'user-feedback'
assignees: ''
---

**App Version:**
**iOS Version:**
**Device:**

## Description
<!-- User's feedback will be added here -->
```

## Step 11: Configure iOS App

Update your iOS app to use the worker URL:

```swift
// In FeedbackConfig or similar
let workerURL = "https://your-app-feedback-prod.your-subdomain.workers.dev"
```

## Monitoring

### View Logs in Real-Time

```bash
npm run tail
```

### View Analytics

Visit Cloudflare Dashboard → Workers & Pages → Select your worker → Analytics

You'll see:
- Request count
- Error rate
- CPU time
- Bandwidth

## Troubleshooting

### "Error: No account_id found"
- Add your account ID to `wrangler.toml`

### "Error: 401 Unauthorized" when calling GitHub
- Check your `GITHUB_TOKEN` is correct
- Verify token has required scopes
- Try regenerating and setting a new token

### "Error: KV namespace not found"
- Create KV namespace (Step 4)
- Update `wrangler.toml` with correct IDs

### Rate limiting not working
- Ensure KV namespace is bound correctly
- Check KV namespace ID in `wrangler.toml`

### CORS errors from iOS app
- Update CORS origin in `src/index.js` to your app's domain
- For development, `*` is fine

## Updating the Worker

After making changes:

```bash
# Test locally first
npm run dev

# Deploy to staging
npm run deploy:staging

# If all good, deploy to production
npm run deploy:production
```

## Cost Monitoring

Free tier includes:
- 100,000 requests/day
- 10ms CPU time per request

Monitor usage in Cloudflare Dashboard. If you exceed limits, pricing is $5/month for 10M requests.

## Next Steps

1. ✅ Set up GitHub labels and templates
2. ✅ Update iOS app to use worker URL
3. ✅ Test end-to-end: iOS app → Worker → GitHub
4. ✅ Set up error monitoring (optional: Sentry integration)
5. ✅ Document API for your framework

## Support

If you run into issues:
- Check Cloudflare Workers docs: https://developers.cloudflare.com/workers/
- Check Wrangler docs: https://developers.cloudflare.com/workers/wrangler/
- GitHub API docs: https://docs.github.com/en/rest

Congratulations! Your feedback system is now live! 🎉
