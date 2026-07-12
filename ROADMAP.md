# IndieFeedback Roadmap

The direction for IndieFeedback: keep the zero-cost, no-database promise while making the system easier to run across a whole portfolio of apps and safer to deploy publicly.

## 1. Core improvements — ✅ done

These benefit everyone — single-app users and multi-app portfolios alike.

### GitHub App authentication (no more token renewal) — ✅
Replace the personal access token with a GitHub App:
- The App's private key **never expires** — no more periodic token renewal.
- Permission is scoped to **Issues: Read & Write** on only the repos you choose.
- The Worker signs a short-lived JWT (WebCrypto, no dependencies) and mints 1-hour installation tokens on demand, cached in KV for ~55 minutes.
- Feedback is created by a clean bot identity (e.g. `indiefeedback[bot]`) instead of a personal account.

### Multi-tenant Worker (one deployment, many apps) — ✅
Each app used to need its own Worker deployment with its own `wrangler.toml`. Now:
- One Worker serves all apps via an `app` parameter (e.g. `?app=myapp`).
- Each app maps to a `REPO_OWNER`/`REPO_NAME` pair in configuration.
- Adding an app to your portfolio becomes a config line, not a new deployment.
- Pairs naturally with the GitHub App: install it once across all your feedback repos.

### Votes stored in GitHub as the source of truth — ✅
Vote data used to live only in Cloudflare KV, split from the feedback itself. Now:
- The authoritative vote ledger is a Worker-maintained comment on each issue (anonymized device hashes).
- KV is a write-through cache for fast reads and per-device dedup, self-healing from the ledger.
- One system owns all the data; losing the KV namespace no longer loses votes.

### Security hardening — ✅
- Rate-limiting falls back to client IP when no `deviceID` is provided.
- The `API_SECRET` shared-secret header (Swift: `apiSecret`) restricts the Worker to your apps.
- CORS is restrictable via the `ALLOWED_ORIGIN` var.

## 2. Open-source hygiene — ✅ done

- ✅ MIT `LICENSE` file
- ✅ `.gitignore` (Xcode user state, build artifacts, private Worker configs)
- ✅ `wrangler.toml.example` with placeholders; real per-app configs stay local and gitignored
- ✅ Removed outdated internal docs and personal identifiers
- ✅ Clean git history

## 3. Release preparation

- ✅ **Consolidate the client code**: `Sources/IndieFeedback/` is the single source of truth — the legacy `Sources/iOS/` copy is gone and both example apps consume the package via a local path dependency.
- ✅ **Tag a release** (`1.1.0`) and recommend a version requirement in the README instead of `branch: "main"`.
- ✅ **CI**: GitHub Actions builds the package + macOS example and runs the Worker unit tests on every push/PR.
- ✅ **Comparison section** in the README (vs Canny/WishKit/Fider) so visitors can self-select quickly.
- ⬜ **README screenshots/GIF** of the iOS and macOS views (needs a worker with real data).
- ⬜ **Flip the repository public**, then submit to the **Swift Package Index**.

---

Contributions and suggestions are welcome — open an issue to discuss.
