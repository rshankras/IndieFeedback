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
- ✅ **README screenshots/GIF** — animated demo + stills of the board, composer with duplicate detection, success screen, and smart prompt.
- ✅ **Repository is public.**
- ✅ **Swift Package Index** submitted ([PackageList#14378](https://github.com/SwiftPackageIndex/PackageList/pull/14378)). Remaining: announce.

## 4. Intuitive feedback UX — ✅ done

Making giving feedback feel like a conversation, not a form:

- ✅ **One-box composer**: a single "What's on your mind?" field — the title derives from the first line, the type (bug/idea) is inferred from keywords and correctable with a tap.
- ✅ **Duplicate detection while typing**: similar existing feedback appears inline with a "vote instead" action (new `/feedback/search` endpoint, debounced, briefly cached).
- ✅ **Success card instead of a dead-end alert**: shows the created item and teaches that feedback is public and votable.
- ✅ **"You asked, we built it" toast** (`.feedbackShippedToast`): celebrates when items this device voted for ship — per-device vote tracking makes this loop nearly free.
- ✅ **Native entry points**: `FeedbackCommands` for the macOS Help menu, `FeedbackSettingsRow` for Settings screens, `FeedbackCenter.present()` for programmatic triggering.
- ✅ **Positive-moment prompts**: `FeedbackTrigger.afterEvents` + `FeedbackEvents.record()` ask for feedback right after the user succeeds at something, not at launch.

## 5. Future ideas

- **Screenshot-on-shake**: auto-capture and annotate a screenshot when shaking to report a bug; would need the GitHub Contents API (committing images to an assets folder) and broader App permissions.
- **On-device AI type/duplicate classification**: use Apple's Foundation Models framework (iOS 26+) as a smarter, still-private upgrade over the keyword heuristic.
- **Localization** of the package UI strings.

---

Contributions and suggestions are welcome — open an issue to discuss.
