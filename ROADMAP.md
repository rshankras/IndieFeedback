# IndieFeedback Roadmap

The direction for IndieFeedback: keep the zero-cost, no-database promise while making the system easier to run across a whole portfolio of apps and safer to deploy publicly.

## 1. Core improvements

These benefit everyone — single-app users and multi-app portfolios alike.

### GitHub App authentication (no more token renewal)
Replace the personal access token with a GitHub App:
- The App's private key **never expires** — no more periodic token renewal.
- Permission is scoped to **Issues: Read & Write** on only the repos you choose.
- The Worker signs a short-lived JWT (WebCrypto, no dependencies) and mints 1-hour installation tokens on demand, cached in KV for ~55 minutes.
- Feedback is created by a clean bot identity (e.g. `indiefeedback[bot]`) instead of a personal account.

### Multi-tenant Worker (one deployment, many apps)
Today each app needs its own Worker deployment with its own `wrangler.toml`. Instead:
- One Worker serves all apps via an `app` parameter (e.g. `?app=myapp`).
- Each app maps to a `REPO_OWNER`/`REPO_NAME` pair in configuration.
- Adding an app to your portfolio becomes a config line, not a new deployment.
- Pairs naturally with the GitHub App: install it once across all your feedback repos.

### Votes stored in GitHub as the source of truth
Vote data currently lives only in Cloudflare KV, split from the feedback itself:
- Move the authoritative vote ledger into GitHub (e.g. a Worker-maintained comment or hidden metadata block on each issue).
- Keep KV as a cache for fast reads and per-device dedup.
- One system owns all the data; losing the KV namespace no longer loses votes.

### Security hardening
- Rate-limit by IP when no `deviceID` is provided (currently a bypass).
- Support the `API_SECRET` shared-secret header so only your apps can hit the Worker.
- Tighten CORS defaults and document the trade-offs.

## 2. Open-source hygiene — ✅ done

- ✅ MIT `LICENSE` file
- ✅ `.gitignore` (Xcode user state, build artifacts, private Worker configs)
- ✅ `wrangler.toml.example` with placeholders; real per-app configs stay local and gitignored
- ✅ Removed outdated internal docs and personal identifiers
- ✅ Clean git history

## 3. Release preparation

- **Consolidate the client code**: make `Sources/IndieFeedback/` the single source of truth — remove the legacy `Sources/iOS/` copy and have both example apps depend on the package via a local path instead of embedding file copies.
- **Tag `1.0.0`** and update the README to recommend a version requirement instead of `branch: "main"`.
- **README polish**: screenshots/GIF of the iOS and macOS views.
- **CI**: GitHub Actions workflow running `swift build` on pull requests.
- **Swift Package Index** submission once public.

---

Contributions and suggestions are welcome — open an issue to discuss.
