# IndieFeedback Worker

Cloudflare Worker that proxies GitHub API requests for the IndieFeedback system.

## Features

- Create GitHub issues (bugs/features) from iOS/macOS apps
- Vote on issues — stored in a bot-maintained ledger comment on each issue (GitHub is the source of truth, KV is the cache)
- Comment on issues
- Fetch feedback list with voting status
- Get product roadmap (milestones)
- **Multi-tenant**: one deployment can serve all your apps via `?app=<id>`
- **GitHub App auth**: mints its own short-lived tokens — no token renewal, ever
- Rate limiting per device (falls back to client IP)
- Response caching for better performance

## Setup

### Prerequisites

1. [Node.js](https://nodejs.org/) (v16+)
2. [Cloudflare account](https://dash.cloudflare.com/sign-up)
3. GitHub credentials: a [GitHub App](https://github.com/settings/apps) (recommended) or a [Personal Access Token](https://github.com/settings/tokens)

### Installation

```bash
# Install dependencies
npm install

# Create your config from the template
cp wrangler.toml.example wrangler.toml

# Login to Cloudflare (first time only)
npx wrangler login

# Create KV namespace for caching
npx wrangler kv:namespace create "FEEDBACK_CACHE"
npx wrangler kv:namespace create "FEEDBACK_CACHE" --preview

# Update wrangler.toml with the KV namespace IDs from above
```

### Configuration

1. **Update wrangler.toml** (created from `wrangler.toml.example` above):
   - Add your `account_id` (found in Cloudflare dashboard)
   - Add the KV namespace IDs
   - Set `REPO_OWNER` and `REPO_NAME` to your feedback repository

2. **Set GitHub credentials** — choose one mode:

   **Mode 1: GitHub App (recommended — never needs renewal)**
   1. Create a GitHub App (Settings → Developer settings → GitHub Apps):
      - Permissions: **Issues: Read & Write** only (add **Contents: Read** if you use the changelog endpoint on a private repo)
      - Uncheck webhooks; no callback URL needed
   2. Install it on your feedback repo(s)
   3. Generate and download a private key, then convert it to PKCS#8:
      ```bash
      openssl pkcs8 -topk8 -inform PEM -outform PEM -nocrypt -in downloaded-key.pem -out app-pkcs8.pem
      ```
   4. Set the secrets:
      ```bash
      npx wrangler secret put GITHUB_APP_ID              # the App ID from its settings page
      npx wrangler secret put GITHUB_APP_PRIVATE_KEY < app-pkcs8.pem
      ```

   **Mode 2: Personal Access Token (simpler)**
   ```bash
   npx wrangler secret put GITHUB_TOKEN
   # Paste your GitHub Personal Access Token when prompted
   # Required scope: repo (or public_repo for public repos)
   # Tip: choose "No expiration" on a classic token, ideally on a
   # machine account limited to your feedback repos
   ```
   If both modes are configured, `GITHUB_TOKEN` wins.

3. **Optional: Set API Secret** (so only your apps can call the worker):
   ```bash
   npx wrangler secret put API_SECRET
   ```
   Clients must then send this value in the `X-API-Secret` header
   (the Swift package's `apiSecret` parameter).

4. **Optional: Serve multiple apps from one worker** — add an `APPS` var
   in `wrangler.toml` mapping app IDs to repos:
   ```toml
   APPS = '{"myapp": {"owner": "you", "repo": "MyApp"}}'
   ```
   Clients select an app with `?app=myapp` (the Swift package's `appID`
   parameter). Requests without `?app=` use `REPO_OWNER`/`REPO_NAME`.

### Development

```bash
# Start local dev server
npm run dev

# Test in browser
open http://localhost:8787/health

# Test with iOS app
# Point your app to: http://localhost:8787
```

### Deployment

```bash
# Deploy to staging
npm run deploy:staging

# Deploy to production
npm run deploy:production

# View logs
npm run tail
```

## API Endpoints

### Health Check
```
GET /health
Response: { "status": "ok", "version": "1.0.0" }
```

### List Feedback
```
GET /feedback/list?deviceID=<uuid>&status=open&page=1&per_page=20
Response: { "items": [...], "totalCount": 100 }
```

### Search Feedback
```
GET /feedback/search?q=dark+mode&deviceID=<uuid>
Response: { "items": [up to 5 matches] }
Used by the app for duplicate detection while composing.
Results cached 60s (the GitHub search API has its own rate limit).
```

### Create Feedback
```
POST /feedback/submit
Body: {
  "deviceID": "ABC-123",
  "type": "feature", // or "bug"
  "title": "Add dark mode",
  "description": "Would love dark mode support",
  "metadata": {
    "appVersion": "1.2.0",
    "iosVersion": "17.1",
    "deviceModel": "iPhone 15 Pro"
  }
}
Response: { "issueNumber": 123, "url": "..." }
```

### Vote on Feedback
```
POST /feedback/{issueNumber}/vote
Body: {
  "deviceID": "ABC-123",
  "reaction": "👍" // or "👎", "❤️", etc.
}
Response: { "success": true, "voteCount": 45 }
```

### Add Comment
```
POST /feedback/{issueNumber}/comment
Body: {
  "deviceID": "ABC-123",
  "comment": "This would be amazing!"
}
Response: { "commentID": 789 }
```

### Get Roadmap
```
GET /roadmap?deviceID=<uuid>
Response: { "milestones": [...] }
```

### Get Changelog
```
GET /changelog?version=1.2.0
Response: { "releases": [...] }
```

## Architecture

```
iOS App → Cloudflare Worker → GitHub API
            ↓
         KV Cache
         (Rate Limiting)
```

## Rate Limiting

- 30 requests per device per hour (configurable via `RATE_LIMIT_PER_HOUR`)
- Uses device UUID for tracking, falling back to client IP for anonymous requests
- Returns 429 status when limit exceeded

## Caching

- Feedback list: 2 minutes (bypass with `&bustCache=1`)
- Roadmap / changelog: 1 hour
- Issue details: 2 minutes
- GitHub App installation tokens: ~55 minutes
- Reduces GitHub API calls and improves performance

## Votes

Votes live in a bot-maintained "ledger" comment on each issue
(`🗳️ N votes` + a hidden JSON block of hashed device IDs). GitHub is the
source of truth; KV caches counts for fast list rendering and self-heals
from the ledger whenever an issue's comments are fetched. Device IDs are
stored as SHA-256 prefixes, so nothing identifying appears in your repo.

## Security

- GitHub credentials never exposed to client
- GitHub App mode: credential is repo-scoped and tokens rotate hourly
- Rate limiting per device with IP fallback prevents abuse
- Optional API secret (`X-API-Secret` header) restricts access to your apps
- CORS restrictable via `ALLOWED_ORIGIN` (default `*`)

## Monitoring

View real-time logs:
```bash
npm run tail
```

View analytics in Cloudflare dashboard:
- Request count
- Response time
- Error rate
- Bandwidth usage

## Cost

- **Free tier**: 100,000 requests/day
- **Paid tier**: $5/month for 10M requests

For typical usage (1000 users × 10 requests/day), you'll stay well within the free tier.

## Troubleshooting

### "Error: No account_id found"
Add your account ID to `wrangler.toml` from Cloudflare dashboard.

### "Error: GitHub API rate limit"
- Check token scopes are correct
- Implement caching to reduce API calls
- Consider upgrading GitHub API rate limits

### "Error: KV namespace not found"
Create and bind KV namespace in `wrangler.toml`.

## License

MIT
