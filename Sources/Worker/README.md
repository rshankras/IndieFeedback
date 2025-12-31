# IndieFeedback Worker

Cloudflare Worker that proxies GitHub API requests for the IndieFeedback system.

## Features

- Create GitHub issues (bugs/features) from iOS app
- Vote on issues using GitHub reactions
- Comment on issues
- Fetch feedback list with voting status
- Get product roadmap (milestones)
- Rate limiting per device
- Response caching for better performance

## Setup

### Prerequisites

1. [Node.js](https://nodejs.org/) (v16+)
2. [Cloudflare account](https://dash.cloudflare.com/sign-up)
3. [GitHub Personal Access Token](https://github.com/settings/tokens)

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

2. **Set GitHub Token**:
   ```bash
   npx wrangler secret put GITHUB_TOKEN
   # Paste your GitHub Personal Access Token when prompted
   ```

   **Token Scopes Required**:
   - `repo` (for private repo) or `public_repo` (for public repo)
   - `write:discussion` (if using GitHub Discussions)

3. **Optional: Set API Secret** (for app authentication):
   ```bash
   npx wrangler secret put API_SECRET
   ```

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

- 30 requests per device per hour (configurable)
- Uses device UUID for tracking
- Returns 429 status when limit exceeded

## Caching

- Feedback list: 5 minutes
- Roadmap: 1 hour
- Issue details: 2 minutes
- Reduces GitHub API calls and improves performance

## Security

- GitHub token never exposed to client
- Device UUID validation
- Rate limiting prevents abuse
- Optional API secret for app authentication
- CORS configured for your app domain only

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
