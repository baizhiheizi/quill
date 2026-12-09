# AGENTS.md

Quill is a Rails monolith for paid publishing. A share of each article payment rewards earlier readers; Mixin handles sign-in and settlement, and MixPay enables cross-asset checkout. The web UI uses ERB, Turbo, Stimulus, and Tailwind.

## Find the right code

| Working on | Start here |
| --- | --- |
| Routes, dashboard, or sign-in | [Architecture](docs/explanation/architecture.md); public routes in `config/routes.rb`, other surfaces in `config/routes/` |
| Article discovery, editing, or paywall | [Services](docs/reference/services.md#article-discovery), [content storage](docs/explanation/content-storage.md), `app/policies/article_policy.rb` |
| JSON API | [HTTP API](docs/reference/api.md); `API::BaseController`, `API::RenderingHelper`, and `test/controllers/api/` |
| Payments, distribution, or retries | [Value net](docs/explanation/value-net.md), [background jobs](docs/reference/background-jobs.md), [Mixin API rate gate](docs/reference/mixin-api-gate.md) |
| Views or JavaScript | [Design system](docs/reference/design-system.md), [Stimulus bundles and lifecycle](docs/reference/stimulus-controllers.md) |
| Notifications | [Notifiers](docs/reference/notifiers.md); declare kinds in `NotificationKind`, dispatch through `Notifiable`, and reuse `Notifiers::Audience` |
| Setup or release | [Local development](docs/how-to/local-development.md), [Kamal deployment](docs/how-to/deploy-with-kamal.md) |

## Contracts to preserve

- **Visibility and access:** `ArticleVisibility` owns discovery and two-way user blocking; discovery does not filter by locale. `ArticlePolicy#show?` controls article visibility and `Article#authorized?` controls full-body access. An API token identifies the viewer; access still follows ownership and purchase rules.
- **Settlement:** Derive payouts from the item ratios. Preserve trace-ID deduplication, order locking, and the funding-wallet ledger invariant. Reading a wallet ID must be side-effect free.
- **UI:** Use `UiHelper` wrappers for shared primitives and tokens from `app/assets/stylesheets/application.tailwind.css`. Keep reader/editor-only dependencies out of the core bundle. For web UI or accessibility review, follow the [design system page](docs/reference/design-system.md); use the `web-design-guidelines` skill when it is installed locally, since skills are not tracked in this repo.
- **Ruby and data:** Start new Ruby files with `# frozen_string_literal: true`. Follow the surrounding namespaces and Omakase style; prefer `.call` for one-shot services and `ApplicationJob` for async work. Keep public UUID route params and existing AASM transitions, counter caches, and association constraints. Run migrations in development; `bin/rails db:migrate` also refreshes the schema dumps and model annotations.
- **Configuration:** The primary database is PostgreSQL; Solid Queue, Cable, and Cache have separate SQLite databases under `storage/`. Keep local settings and real credential values or decryption keys out of Git.

## Verify changes

Use the tool versions in [`.ruby-version`](.ruby-version), [`mise.toml`](mise.toml), and [`package.json`](package.json). On a fresh test checkout with PostgreSQL running, run `RAILS_ENV=test bin/setup --skip-server`. The test environment ships with test credentials. For a running development app, follow the [local setup guide](docs/how-to/local-development.md).

| Change | Checks |
| --- | --- |
| Rails behavior | `bin/rails test test/path/to_test.rb` for the affected files; `bin/rails test` for the full Ruby suite excluding browser tests |
| Ruby style or autoloading | `bin/rubocop` and `bin/rails zeitwerk:check` |
| Views or JavaScript | `bin/lint-design-system`; for JS, `bun run lint-check` and `bun run test:js`. Build assets with `bun run build` and `bun run build:css`; use `bin/rails test:system` for browser flows. |
| Performance | [Benchmark scenarios](test/benchmarks/README.md) and [measurement commands](docs/how-to/local-development.md#measure-performance) |

Rails tests use Minitest, `test/fixtures/`, and [shared helpers](test/support/) for integrations such as Mixin. Stub external services in tests. In integration tests, inherit `IntegrationTestCase` and call `sign_in(user)`; assigning the session directly does not persist. [Check CI](.github/workflows/check.yml) runs [`bin/ci`](config/ci.rb), Zeitwerk, and the blocking design-system lint.

Deploys are manual. The Release workflow and `bin/kamal` commands target the production host, so run them only when the operator asks.

Update the relevant page in the [docs index](docs/README.md) when a command, public behavior, or subsystem contract changes.
