# Architecture

Quill is a Rails monolith. The public site, dashboard, admin, JSON API, and Grover share models and persistence. Solid Queue runs background work; Solid Cable carries live updates.

## Surfaces

| Surface | Routes | Purpose |
| --- | --- | --- |
| Public web and editor | [`config/routes.rb`](../../config/routes.rb) | Discovery, reading, authoring, sign-in, and checkout |
| `/dashboard` | [`config/routes/dashboard.rb`](../../config/routes/dashboard.rb) | Reading and writing workspaces, earnings, account, and inbox |
| `/admin` | [`config/routes/admin.rb`](../../config/routes/admin.rb) | Moderation, payment operations, and job monitoring |
| `/api` | [`config/routes/api.rb`](../../config/routes/api.rb) | [JSON article and user-filter endpoints](../reference/api.md) |
| `/grover` | [`config/routes/grover.rb`](../../config/routes/grover.rb) | HTML used to render article posters and collection covers |

[`Dashboard::HomeController`](../../app/controllers/dashboard/home_controller.rb) owns Overview, Read, Write, Finances, and Account. Old bookmarks redirect from `readings` to `read`, `authorings` to `write`, and `settings` to `account` with `tab` preserved. `stats` redirects to the dashboard root.

## Article lifecycle and access

[`Article`](../../app/models/article.rb) starts as `drafted`. Publishing or republishing transitions it to `published`; the first publication sets `published_at`, enqueues subscriber notifications, and subscribes the author to comments. Hiding and blocking have separate AASM transitions. See [Content storage](content-storage.md) for the body, snapshot, and poster paths.

Discovery goes through [`ArticleVisibility`](../../app/services/article_visibility.rb). It applies two-way user blocking to discovery, with explicit exceptions for surfaces that list existing access, such as bought articles and the reference picker. Discovery spans all article languages; the visitor's locale controls UI copy and the article's detected `locale` is metadata. See [Services → Article discovery](../reference/services.md#article-discovery).

Record visibility and full-body access are separate checks. Follow [`ArticlePolicy`](../../app/policies/article_policy.rb) and `Article#authorized?` when changing the reader path. The JSON API's [show endpoint](../reference/api.md#show-an-article) can return a preview without full `content`.

## Payment flow

[`PreOrder`](../../app/models/pre_order.rb) starts checkout through Mixin or [`MixpayPreOrder`](../../app/models/mixpay_pre_order.rb). [`bin/mixin_blaze`](../../bin/mixin_blaze) polls Safe snapshots. A matching incoming payment can create an `Order`; the order then enqueues distribution after commit:

```text
MixinNetworkSnapshot → Payment → Order → Orders::DistributeJob
  → Orders::DistributeService → Transfer → Transfers::ProcessJob
```

Each revenue transfer points back to its order through the polymorphic `source` association. See [Value net](value-net.md) for payout and ledger rules, [Background jobs](../reference/background-jobs.md) for recovery paths, and [Mixin API rate gate](../reference/mixin-api-gate.md) for HTTP backoff.

## Persistence

[`config/database.yml`](../../config/database.yml) configures PostgreSQL for application records and one SQLite file each for Solid Queue, Solid Cable, and Solid Cache under `storage/`. Production uses all three; development uses Solid Cache when caching is enabled. `bin/rails db:prepare` prepares the databases for the selected environment.

Article content is served from Quill's own records. ActiveStorage stores media through the environment's configured service. See [Content storage](content-storage.md) for the boundaries.

## Identity and notifications

- **Web:** `POST /auth/mixin` starts the CSRF-protected [OmniAuth strategy](../../config/initializers/omniauth.rb) with `PROFILE:READ`. [`Oauth::CallbacksController`](../../app/controllers/oauth/callbacks_controller.rb) calls [the sign-in service](../reference/services.md#oauth-sign-in) and establishes the session. [`SessionsController`](../../app/controllers/sessions_controller.rb) serves the login page, handles logout, and retains Twitter account linking.
- **API and admin:** The API identifies users through `AccessToken` and applies Pundit policies. Admin uses a separate `Administrator` session; operational routes such as Mission Control live under `/admin`.
- **Notifications:** [Notifiers](../reference/notifiers.md) persist events for recipients and handle web and Mixin delivery. Operational alerts can use `AdminNotificationService`.

## Frontend and configuration

ERB and Turbo render and update the web UI; Tailwind and [`UiHelper`](../../app/helpers/ui_helper.rb) provide the [design system](../reference/design-system.md). esbuild [bundles Stimulus controllers by surface](../reference/stimulus-controllers.md#bundle-boundaries). User-facing translations live in [`config/locales/`](../../config/locales/).

[`config/settings.yml`](../../config/settings.yml) defines shared non-secret settings such as the host, supported assets, and gate limits. Rails credentials hold integration keys. Use the [local development guide](../how-to/local-development.md) for environment overrides.
