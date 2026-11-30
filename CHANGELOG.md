# Changelog

## Unreleased

### mixin_bot 3.0, and the Blaze reactor that never ran

`mixin_bot` moved to the 3.0 line (locked 3.0.2; the `~> 3.0` Gemfile pin was
lifted to unversioned in the Ruby 4.0.9 bundle, same policy as the `json`
pin above). #2122 moved the realtime feed onto the gem's
`MixinBot::Blaze::Reactor` (async-websocket), but the inbound feed it served
had been dead for years: the `Settings.blaze_enable` gate was false in
production since October 2022 (4e581c10) and the key was deleted from
`settings.yml` outright in #2094, so `bin/mixin_blaze` resolved it to `nil`
and the reactor thread never started anywhere — the wiring shipped as a
zombie. The whole Blaze inbound subsystem was retired on 2026-11-06
(bac11d3c): the gated reactor thread, the `QuillBot` reactor wiring, and the
`MixinMessage` model with its `MixinMessages::ProcessJob` were deleted, and
the write-dead `mixin_messages` table was dropped (20261106050456).

What remains: `MixinMessages::SendJob` — every outbound bot message
(notifiers, the exception notifier, the daily report, admin broadcasts) —
and `bin/mixin_blaze`, now only the Safe snapshot poller; the Kamal `blaze`
role and the Procfile.dev entry keep running it.

### The `json` pin, lifted

`json` is no longer pinned (locked 3.1.0, #2206).

The pin was necessary on Rails 8.1.3.1, which called `JSON.parse(source,
options)` positionally; json 3 dropped the positional options hash, so **every
json column read raised `ArgumentError` and 500ed any controller that touched
one**. Dependabot #2125 bumped to json 3.0.2 and broke main; #2130 reverted it.

Rails 8.1.4 (locked since #2152) calls `JSON.parse(source, **options)`, which
json 3 accepts, so the condition the pin was waiting for was met and #2206
dropped the pin: `gem "json"` is unversioned and the suite runs green on json
3.1. The constraint moved into the `Gemfile` comment, where it belongs — the
real requirement is `rails >= 8.1.4`, not a json version.

### Crash fixes

- **Profile tab crash (#2105)** — any `tab` param other than
  `published`/`bought` left the articles relation `nil` and blew up on
  `.with_associations` (`NoMethodError`). Unknown tabs now fall back to
  `published`.
- **Output buffer encoding (#2107)** — a binary-tagged (ASCII-8BIT) string
  carrying non-ASCII bytes raised `Encoding::CompatibilityError` against a
  UTF-8 output buffer, 500ing the page for every visitor (PostHog 01a0918e:
  14 users hit `/articles` in a 7-second window). Binary-tagged strings are
  re-tagged to UTF-8 on each `append=` path, since `append=`/`concat` are
  class-body aliases of `<<` and would otherwise bypass a prepended `<<`.
- **Unvalidated query params (#2181)** — three pre-order actions and twelve
  admin index actions raised `NoMethodError` on an unknown value. The
  pre-order flow now redirects for an unknown article or an unsupported order
  type, and validates the order type before it can skip authorization; the
  price helper falls back to the item's own price instead of `nil`; the turbo
  stream falls back to the pre-order's currency for an unknown
  `pay_asset_id`; `MixpayPreOrder#pay_url` takes the same optional argument
  as the base class; and the twelve admin indexes match `order_by`/`filter`
  against an allow-list.
- **`Pagy::OptionError` on an out-of-range `?page=` (#2163)** — pagy's
  `CountlessPaginator` raises when `?page=` is out of range, and the first
  fix only covered `ApplicationController`. `Admin::BaseController` is a
  separate hierarchy, so all thirteen admin paginating actions still 500'd on
  `?page=0`. A shared `CoercesPaginationParams` concern now coerces the
  parameter in both base controllers.
- **Unknown dashboard tab (#2178)** — an unrecognised `?tab=` on the dashboard
  articles index left the scope nil and raised `NoMethodError`. It now falls
  back to `drafted`, with the same `presence_in` guard the users' articles
  index adopted for #2105.
- **Nil currency on an article create (#2171)** — `Article#setup_attributes`
  forced every new article to BTC, discarding the asset the author picked in
  the editor, and `ensure_price_not_too_low` dereferenced `currency`
  unconditionally, so an `asset_id` with no `Currency` row raised
  `NoMethodError` (HTTP 500) instead of failing validation.
- **Blank cache keys from user input (#2232)** — three live paths raised
  `ArgumentError: key cannot be blank` (the PostHog alert in #2222).
  `Dashboard::ProfileSettingsController#verify_email` is public and fetched
  `Rails.cache.fetch params[:code]` before checking the param, so a request
  without `code` crashed; it now renders the existing failure UI.
  `HtmlPostProcessor#decorate_image` fetched image dimensions with the raw
  `src` attribute, so an article body containing an `<img>` without a src
  500ed the whole render; src-less images are now left undecorated.
  `SessionsController#twitter` read `params[:state]` unguarded, and its
  early `redirect_to` guards fell through to `auth[:uid]` on `nil`
  (`redirect_to` does not halt); the handler now returns after each guard
  and bounces on a blank state. The Twitter handler itself is still
  unreachable — the omniauth catch-all at `config/routes.rb:21` shadows
  `auth/twitter/callback` — and a routing test pins that shadowing so a
  re-order is a visible, deliberate change rather than an accident.
- **Stale or crafted Mixpay pre-order links (#2234)** — the mixpay button
  encodes the item's class and id in the query string, and
  `MixpayPreOrdersController#show` trusted both. Four inputs raised before
  the action could redirect: an unknown `item_id` hit
  `ActiveRecord::RecordNotFound` in the failure branch, a missing
  `item_type`/`item_id` called `payment_trace_id` on `nil`, a garbage
  `item_type` was constantized (`NameError`), and a failed save for a
  collection built an article-only URL (`UrlGenerationError` — the URL
  generation predates collection pre-orders). Following the #2181
  hardening, the action resolves the item up front (a `presence_in`
  allow-list on `Article` and `Collection`, `find_by` instead of `find`)
  and redirects home when it does not resolve; the failed-save branch routes
  by item class, mirroring `PreOrdersController#show`, so a collection
  failure now lands on the collection page.
- **A client-supplied `Client-Ip` header 500ed the request (#2243)** —
  `ActionDispatch::RemoteIp` raises `IpSpoofAttackError` when a request
  carries both a `Client-Ip` header and an `X-Forwarded-For` chain that
  disagrees with it. kamal-proxy sets `X-Forwarded-For` itself and forwards
  client headers untouched, so any caller could 500 a request at will by
  sending a stale `Client-Ip`. The spoofing check is now off
  (`config.action_dispatch.ip_spoofing_check = false`); the client address
  still resolves from the proxy-set chain.
- **`GET /collections` 500ed on a missing template** — the public collections
  resource routed an `index` action, but no index template ever existed
  (`ActionView::MissingTemplate`), so `/collections` returned a 500. Nothing
  links to the index — collections are reached via their show-page URLs — so
  the route is pruned and the URL now 404s like any other unknown path;
  `show`/`share` and the nested articles/subscribers indexes are unchanged.
- **`API::ArticlesController` 500ed on a malformed `?limit=`** — the public
  articles index passed the raw query param into `.limit`, so `abc` and a
  blank value raised `ArgumentError` inside `Relation#limit`, an array
  raised `TypeError`, and a negative value reached Postgres
  (`PG::InvalidRowCountInLimitClause`) — all 500s on an unauthenticated
  endpoint. `capped_limit` now mirrors the sibling `?offset=` guard: only
  digit strings are honored (clamped at 100); anything else falls back to
  the default 20. Digit inputs behave exactly as before.
- **A CITE transfer memo with an unresolvable uuid wedged the snapshot
  pipeline** — the memo is arbitrary on-chain data and `Mixin::Memo.quill_payment?`
  (the snapshot gate) validates key presence, not that the cited uuid
  resolves, so a crafted `{"t":"CITE","a":<any>,"c":<bogus>}` passed the gate
  and then `Payment#setup_attributes` raised `NoMethodError` on
  `Article.find_by(...).author`. `MixinNetworkSnapshot#process!` never
  reached `touch_proccessed_at`, so `MixinNetworkSnapshots::ProcessJob`
  failed on every attempt and the recurring `MonitorJob` died on the wedged
  snapshot before reaching its admin alert — the stuck snapshot was never
  surfaced. The lookup is now nil-safe (`&.author`), matching every sibling
  lookup in the model: the snapshot processes, and the payment persists paid
  with a nil payer — no order is placed and no refund transfer is generated
  (the refund path returns early for a nil payer).
- **kramdown 2.6's nested-depth limit could 500 public pages** — the 2.6
  upgrade made kramdown raise `Kramdown::Error` for content nested deeper
  than 100 block levels, where 2.5 rendered the same input fine, and
  `MarkdownRenderService` had no rescue — author-supplied markdown (e.g. a
  collection description) would 500 its public page on every visit.
  `MarkdownRenderService` now degrades past the limit to sanitized plain
  text and logs a warning.
- **Admin bonuses raised `PG::UndefinedTable` on every request** — Rails'
  default `/s$/ → s` plural rule leaves "bonus" unchanged, so the `Bonus`
  model resolved to a nonexistent singular `bonus` table while the migration
  (20201126025923) created `bonuses`. Every admin bonuses query (index,
  create, deliver — the whole `Admin::BonusesController` surface) 500'd, and
  the bonus transfer flow in `Transfer#process!` could never run. The test
  suite had papered over this by overriding `Bonus.table_name = "bonuses"`
  per example; an `inflect.irregular "bonus", "bonuses"` rule fixes the root
  cause, and also repairs the URL helpers the admin views call
  (`new_admin_bonus_path`, `admin_bonus_deliver_path`), which the broken
  inflector mis-generated as `bonuse`. The per-test overrides are removed and
  the previously skipped "process! drives a Bonus source through complete!"
  transfer test now runs for real.
- **Legacy `blob://` images 500'd their articles, and FastImage read server
  paths (#2296)** — #2176 sanitizes author HTML before the post-processor,
  and the sanitizer drops an `img[src]` whose scheme is not on Loofah's
  allow-list; `blob` is not on it. The Markdown editor recorded every upload
  as `blob://<key>/<filename>` and left resolving it to
  `MarkdownRenderService#normalize_image_src`, which that ordering made
  unreachable, so every legacy upload rendered as a src-less `<img>`. On the
  code in production (`c205bc29`) a src-less image raises
  `ArgumentError: key cannot be blank` in `decorate_image` — the #2232
  fingerprint, which PostHog still shows 43 times on two free articles since
  the 2026-11-04 deploy — through `Article#thumb_url`, which renders the
  whole article to find the og:image. #2232 keeps the page up but leaves
  those images broken. The lookup now runs before sanitization, and only for
  `:full`: `content_body` (`:default`) is what an `ArticleSnapshot` digests.
  The same method also still failed on main for another class of input.
  FastImage treats any source that is not an http(s) URL or `data:` URI as a
  path on the server and opens it with `File.open`, so `![](/)` raised
  `Errno::EISDIR`, which is outside FastImage's rescue list. Only the
  sources FastImage does not open as files are measured now.

### Security

- **Stored XSS in article HTML (#2176)** — ActionText only sanitizes a
  `RichText` when it is rendered through `ActionText::ContentHelper`, and
  all three render paths read the raw fragment instead, so a `<script>` tag
  posted alongside an article reached every reader's page. An allow-list
  sanitizer (`HtmlSanitizer`) now runs inside both render services, covering
  the article body, the API's paid-content body and collection
  descriptions. A disallowed element is pruned together with its content, so
  a `<script>` never survives even as inert text. `iframe` stays allowed in
  the sanitizer on purpose, so the narrow per-source policy lives in one
  place: `HtmlPostProcessor#escape_iframes` removes every iframe whose `src`
  is not a YouTube URL.
- **A client-chosen rate-limit bucket via the `Forwarded` header** — Rack
  resolves the client address by preferring the RFC 7239 `Forwarded` header
  over `X-Forwarded-For`, and kamal-proxy forwards `Forwarded` untouched, so
  a caller could rotate `Forwarded: for=<random>` and land in a fresh
  `Rack::Attack` bucket on every request — defeating the admin-login
  brute-force limit (5 per 20s), the OAuth callback limit (10 per minute) and
  the catch-all IP limit. `Rack::Request.forwarded_priority` is now
  `[:x_forwarded]`, so only the header kamal-proxy actually sets is trusted.

### Corrections

- **The profile form and several UI labels rendered "translation missing"** —
  four `activerecord.attributes.user` labels (`name`, `avatar`, `biography`,
  `email`) existed in zh-CN (and mostly ja) but not in `en`, so the default
  locale rendered the raw missing-translation string on the profile-settings
  form; `verify_email_subject` was defined only in zh-CN, so en/ja
  verification emails carried the missing-translation text in their subject;
  and `delete_article`, `edit_collection`, and `draft` had no definition in
  any locale at all. A further set of rendered keys (`close`, `free`,
  `reply`, `not_authorized`, `connect_wallet_modal_intro`, the
  notification-card strings) existed nowhere and silently fell back to
  hardcoded English through `default:`, leaking it to ja/zh-CN readers. All
  of them are defined in all three locales now, the edit-collection page's
  mobile topbar no longer reuses the "new collection" title, and
  `LocaleCompletenessTest` pins every previously-missing key in en, ja, and
  zh-CN (red-checked).
- **A double-clicked Deliver on an admin bonus raised a 500** —
  `Admin::BonusesController#deliver` checked `drafted?` outside the lock, so
  two rapid POSTs both passed the check; the loser then ran `deliver!` inside
  `with_lock` on a bonus the first request had already moved to `delivering`,
  and the `AASM::InvalidTransition` escaped as an unhandled 500.
  `Bonus#deliver_with_lock!` now re-checks `drafted?` inside the lock —
  `with_lock` reloads the row, so the concurrent re-delivery becomes a no-op
  and the second request simply re-renders the refreshed row (the same
  idempotency idiom `Payment#generate_order!` uses).
- **Clearing an article's price raised a 500 instead of reporting the error** —
  `Article#ensure_price_not_too_low` called `price.positive?` whenever the price
  changed, but an update that clears the price field reaches it with
  `price = nil` (a blank field casts to nil on the decimal column), so
  `NoMethodError` escaped and the editor save 500ed instead of failing the
  `validates :price, presence: true` the model already declares. The floor
  check now no-ops for a nil price and the presence validation reports
  `Price can't be blank` normally.
- **The dashboard collections index rendered the whole list unpaginated** —
  every sibling dashboard index (articles, orders, payments, transfers,
  notifications) pages its list with pagy, but `/dashboard/collections`
  materialised the author's entire collection set on one render. It now
  paginates like its siblings: the index mounts the `infinite-scroll`
  controller with its scroll sentinel, and a turbo-stream template appends
  each further page of collections, so the rows past the first page stay
  reachable.
- **The stale-snapshot watchdog reported the wrong count, or nothing at all**
  — `MixinNetworkSnapshots::MonitorJob` re-read `snapshots.count` after
  processing the backlog, but the relation re-queries `processed_at IS NULL`
  on every `count`, so when the sweep succeeded the alert read "There are 0
  unprocessed snapshots"; and because the loop was `snapshots.map(&:process!)`,
  one raising snapshot (e.g. `Payment.find_or_create_by!`) aborted the whole
  job before the alert could fire — the monitor never alerted in exactly the
  stuck state it exists to report. It now captures the delayed count before
  processing, iterates with `find_each`, and isolates per-row failures with a
  logged rescue so the alert always fires, mirroring
  `Transfers::MonitorJob`. A row that still fails is reported to error
  tracking (`Rails.error.report`, handled/warning) and counted in the alert,
  so "recovered" and "still broken" no longer read the same.
- **A no-JS article save silently overwrote a concurrent save** — the editor
  form only exposed `lock_version` to Stimulus, as a
  `data-article-form-lock-version-param` attribute the autosave read, and
  Rails' `form_with` does not emit a hidden `lock_version` field. A plain
  form submit therefore carried no version at all, so the optimistic-lock
  check never ran on that path and a browser without JavaScript overwrote
  whatever the other session had saved — no conflict, no warning. The form
  now submits `article[lock_version]` (and the turbo_stream responses that
  refresh the version refresh the field with it), and the HTML branch of the
  stale-lock rescue re-renders the editor with a 409 and a conflict alert
  instead of raising `ActionController::UnknownFormat`.
- **`RevenueBot.api` was always `nil` in lazy-loaded processes** — unlike
  `QuillBot`, `RevenueBot` never required `mixin_api/gate`, and `MixinApi.wrap`
  is defined in that file. In any process that does not eager-load (development
  server and console; the test environment unless `CI` is set) the call rescued
  a `NoMethodError` into a `nil` client, so every `RevenueBot` notification
  silently fell back to `QuillBot` locally regardless of the bot's credentials.
  It now names the same `require_dependency "mixin_api/gate"` that
  `quill_bot.rb` has carried for exactly this reason.
- **Untranslated Japanese strings on the dashboard and collection pages** —
  four view keys had no Japanese text: `start_reading` (the dashboard home
  link), `connect`/`reconnect` (the settings page's Twitter authorization
  links) and `buy_collection` (the collection page's buy button). The
  dashboard article page's `reader_revenue_total` label existed in no
  complete form: `en` never defined it, `ja` defined only a misspelled
  `reader_tevenue_total` so the finished translation was never found, and
  `zh-CN` was the sole locale that could render it. Production enables
  `config.i18n.fallbacks`, so the four missing view keys fell back to
  their English text — the collection buy button read "Subscribe" — rather
  than `translation missing`; the article `reader_revenue_total` label was
  the one that reached readers as `translation missing`, since neither `en`
  nor `ja` defined it. `views.ja` gained the four keys (the stale
  `subscribe_collection` remnant is gone), `models.ja` gained the article
  stat labels the dashboard article page renders (`pre_orders_count`, the
  two view counters, `shares_count`) with the typo fixed, and `models.en`
  gained `reader_revenue_total` while dropping the unused
  `collection_revenue_total`. A new
  `test/i18n/locale_completeness_test.rb` fails whenever an `en` leaf key
  in the `views`/`models`/`notifications` families is absent from `ja` or
  `zh-CN`, so the drift cannot ship unnoticed again.
- **Admin "Created ASC" sort (#2184)** — the `created_at_asc` branch of the
  sort switch in `Admin::ArticlesController` and `Admin::CommentsController`
  ordered by `updated_at DESC`, the opposite of the label and of the other
  ten admin indexes. Both now order by `created_at ASC`.
- **Article asset selection (#2171)** — the editor's asset selector was
  silently discarded on create (it was honoured on update). The chosen
  `asset_id` is now preserved.
- **Admin sort options that did not match their columns (#2186)** — the admin
  users list renders `author_revenue_total_usd`, but its "Revenue" option
  ordered by author *and* reader revenue (`User.order_by_revenue_total`), so
  the list was never ordered by the number on screen. The collections list
  offered only `created_at` sorts, labelled just "DESC"/"ASC", leaving it
  ambiguous which timestamp was being sorted. Users now sort by the author
  revenue the column displays (total revenue remains as its own labelled
  option), and collections gained the missing `updated_at` sorts; all four
  options are named after the column they order.
- **Design-system source links 404ed (#2189)** — the `/design-system` page
  built each primitive's "source" link from the app host, a URL that does not
  exist. The links now point at each primitive's file in the GitHub
  repository.

### Performance

Two indexes the article surfaces needed but the schema did not have, one
authorization lookup the article page was repeating, and two per-row query
chains — the comments list and header live search — collapsed into preloads.
The landing page also stops running its discovery work on the visits that end
in the feed redirect. Four more surfaces that draw an avatar per row join
them with the same preload treatment: the article-reference picker, the admin
sessions index, the admin collections index, and the dashboard's list of
subscribers.

- **The article-reference picker queried the author of every reachable
  article** — the picker (`/article_references`, the author-selector in the
  editor) is an access listing: it serialises every article the viewer can
  reach — bought, own and free — and is not paginated. Each row reads
  `author.name`, `author.avatar_image_url` and `author.mixin_uuid`, so
  without a preload the request paid a users SELECT per reachable article
  (plus attachment/authorization lookups inside the avatar) — growing with
  the viewer's whole accessible history, not with the page. The relation now
  carries `includes(author: User::AVATAR_PRELOADS)`, the same chain every
  other avatar surface preloads; a three-author picker drops from 4 users
  queries to 2 (viewer + one preload), and the count no longer scales with
  the result set. The picker's *search* branch — the one the editor actually
  uses on every keystroke — rebuilds the relation through Ransack, so it is
  budgeted separately and stays on the preload path.
- **The admin sessions index queried users per row** — every row renders
  `admin/users/field`, whose avatar helper walks the attachment / blob /
  authorization chain, so a page of sessions cost a users SELECT per row
  (measured: 2 rows → 2 queries, the same shape `Admin::BonusesController`
  had before its includes). The index now preloads
  `user: User::AVATAR_PRELOADS`; the whole page resolves its users in one
  query regardless of row count.
- **The admin collections index paid the whole avatar chain per row** — the
  author rows were already preloaded (`includes(:author)`), but the avatar
  itself was not, so every row still walked the attachment / blob /
  authorization chain — ~5 SELECTs per row. The relation now carries
  `includes(author: User::AVATAR_PRELOADS)`, and a page of collections
  resolves its avatars in one query per chain whatever the row count.
- **The dashboard's subscriber list paid the avatar chain per row** — the
  same shape, one surface over: `Dashboard::SubscribeByUsersController`
  preloaded nothing at all, so every subscriber row cost its own avatar
  SELECTs. It now carries `User::AVATAR_PRELOADS` like its sibling
  `Dashboard::SubscribeUsersController`.
- **The subscribe button asked the database once per row** — the button
  partials asked `current_user.subscribe_user?(user)` for every row even
  where the controller had already primed the answer as a set of ids: the
  primed set was consulted only as a fast path for the "Subscribed" case, so
  a "not subscribed" row fell through to a live query. That set holds
  *every* target the viewer subscribed to, so it answers both cases — the
  partials now read it as the answer and fall back to the live check only
  where no controller primed it (the guest-facing surfaces and the
  subscribe/destroy turbo-stream frames). A list of subscribers costs one
  SELECT for the page instead of one per row.
- **The tag and article subscribe buttons kept asking once per row** — the
  same shape survived on the two action verbs `ViewerActionSets` did not
  cover yet. The dashboard's subscribed-tags and subscribed-articles lists
  ran the live `subscribe_tag?` / `commenting_subscribe_article?` check for
  every row (a pagy page of the default size, so up to a page of actions
  SELECTs per render), and the home widgets — hot tags and active authors,
  both mounted as turbo-frame srcs on the signed-in feed — rendered their
  buttons unprimed for signed-in visitors. Both verbs join
  `ViewerActionSets`, the four controllers prime the set
  (`ids_for(:subscribe_tag)` / `ids_for(:commenting_subscribe_article)`),
  and the two partials read it through `viewer_subscribed_to_tag?` /
  `viewer_commenting_subscribed_to?`, which keep the live-check fallback
  for the single-tag and single-article surfaces. A page of rows costs one
  actions SELECT for the button states instead of one per row.
- **Mark-all-read issued one UPDATE per unread notification** — the
  dashboard's "read all" (`Dashboard::ReadNotificationsController#create`)
  looped `notification.mark_as_read!` over the user's unread rows, one UPDATE
  each, carrying a per-row `ActiveJob::SerializationError` rescue from the
  Noticed 1.x era (marking a notification read then re-serialised its params
  into background jobs, so the offending row was destroyed as a workaround).
  Noticed 3's `mark_as_read!` is a plain attribute update and the app adds no
  callbacks to `Noticed::Notification`, so the rescue has nothing left to
  catch. The action now calls the gem's bulk `unread.mark_as_read` — one
  UPDATE for the whole inbox, whatever the unread count.

- **`articles (state, published_at)`** — `state` was unindexed, so every
  `Article.only_published` query seq-scanned the table: the web feed, the
  JSON API index, the home page's article count and revenue sum, and the
  admin articles index. `published_at` was unindexed too, so the "lately"
  feed sort (`ORDER BY published_at DESC`) sorted the whole published set
  before taking 50 rows. With the composite index the "lately" feed is a
  backward index scan that returns rows already in order.
- **`taggings (article_id)`** — the only index on `taggings` was
  `(tag_id, article_id)`, which cannot answer a lookup by `article_id`
  alone. Every article list preloads `:tags` through that join
  (`Article.with_associations` → `includes(:tags)`), so the preload seq-scanned
  `taggings` on every feed page.
- **`Article#authorized?` asks the database once per reader** — the article
  page asks the same question about the same reader seven times: the policy,
  the content partial, the comments card, the buyers list, the mobile
  floating bar and the controller's impression tag all call `authorized?`.
  Each call re-ran the same buy-order lookup, rebuilding the relation and
  regenerating the SQL every time. The answer is now cached on the instance,
  which lasts exactly one request — an order for the article and the reader
  is only ever created by `Payment#generate_order!`, and that runs in a
  background job, never in the request that renders the page.

  On a paid article viewed by a signed-in reader who has not bought it, the
  seven lookups cost about 5.8 ms; the cached answer costs about 0.2 ms.
- **Comments list preloads everything one row touches (#2219)** — the
  article page's comments turbo frame fired a SELECT per comment row: each
  row's rich text, its commentable plus that article's buy-order lookup for
  the reply gate, the quoted comment with its author and body, and the
  viewer's per-row upvote/downvote checks. On a representative 13-comment
  page that measured 69 SQL statements for a signed-in reader and 39 for a
  guest. The index now preloads author avatar chains (`User::AVATAR_PRELOADS`),
  the commentable with its author, both rich-text bodies and the quote chain,
  and primes page-scoped viewer vote sets via `ViewerActionSets#ids_for`,
  which gains the `upvote_comment`/`downvote_comment` verbs and an optional
  `target_ids:` scope. Measured on the same page: 22 signed-in, 14 guest.
  Query-count tests pin the budgets and fail on the unpatched code.
- **Live search preloads the avatar chain (#2221)** — the header live search
  fires one turbo-stream request per keystroke (300 ms debounce) and rendered
  `shared/_avatar` with `thumb: true` per user hit, each hit walking the
  avatar chain unpaged: an authorization SELECT plus an attachment SELECT per
  row, measuring 22 SQL statements on a full page of 10 hits. The ransack
  result now applies the shared `User::AVATAR_PRELOADS`, as every other
  avatar surface already does; the same page costs 4 statements regardless of
  hit count, and a query-budget test pins the page to 8.
- **The landing page skips its discovery work when it redirects (#2236)** —
  `HomeController#index` short-circuits signed-in and mobile visitors to the
  feed, but `redirect_to` does not halt the action, so the platform-stat
  aggregates, the hot-tags sample and the active-authors sample still ran and
  were discarded on every redirecting visit — the two `RANDOM()` sample
  queries in production, four aggregate queries when the caches are cold.
  The action now returns the redirect, and query-count tests pin the redirect
  path to zero discovery SQL (both fail with the full wasted query list on
  the unpatched code).
- **The inbox stops sorting the recipient's whole match set** — the
  notifications page paginates `notifications.for_web.newest_first`, but the
  recipient index on `noticed_notifications` stopped at `web_visible`, so
  every page view read and sorted the recipient's entire web-visible set
  before taking its 50 rows. That index is replaced with a composite ending
  in `created_at`, so Postgres walks it backwards in order and stops at the
  page boundary. On a synthetic 5,000-notification inbox the page plan goes
  from a scan-and-sort to an ordered backward index scan (cost ≈313 → ≈4.4);
  the unread-badge queries (`unread.for_web.count` / `exists?`) share the
  index prefix. The migration runs `ANALYZE` on `noticed_notifications`
  alone — the one table it re-indexes.
- **The inbox composite drops its now-redundant sibling** — the standalone
  two-column recipient index on `noticed_notifications` predates the
  composite above, whose leftmost prefix (`recipient_type`, `recipient_id`)
  serves every lookup that index could. Every notification insert was still
  maintaining it, so the migration removes it; the composite's `down` and
  the original migrations keep older paths intact.
- **`orders` / `pre_orders` payment-critical `trace_id` lookups** — every
  purchase consults a trace id: `Payment`'s trace-keyed `has_one :order`
  issues `WHERE orders.trace_id = ?` behind `find_or_create_by!` on the
  order-placement path, and `Purchasable#payment_trace_id` probes
  `PreOrder.exists?(trace_id: ...)` in its dedup loop; each purchase's
  revenue distribution then resolves the order with
  `Order.find_by(trace_id:)` in `Orders::DistributeJob`. Neither column was
  indexed, so all of those lookups seq-scanned their tables. Plain b-tree
  indexes on both columns now serve them: on a synthetic 100,000-order /
  50,000-pre-order dataset, the orders lookup goes 5.0 ms → 0.019 ms and
  the pre_orders probe 3.8 ms → 0.010 ms. `bin/measure-trace-id-indexes`
  reproduces the measurement the same way `bin/measure-feed-indexes` does
  for the feed: it seeds the synthetic dataset inside a transaction it
  rolls back, then runs `EXPLAIN (ANALYZE, BUFFERS)` with and without the
  indexes. The early-reader revenue aggregate groups *by*
  trace_id without filtering on it, so it keeps its existing
  `(item_type, item_id)` plan; guard tests pin both new indexes to the
  schema.

The feed-index migration above also runs `ANALYZE` on both tables. Postgres
collects per-index statistics during `ANALYZE`, and an index added to a
populated table has none — without them the planner will not choose the
ordered index scan, so the index would sit unused until the next autovacuum.

`bin/measure-feed-indexes` reproduces the measurement: it seeds a synthetic
dataset inside a transaction it rolls back, then runs `EXPLAIN (ANALYZE,
BUFFERS)` on the queries the feed issues, with and without the indexes. On
20,000 articles with 30% published, the "lately" feed sort goes from a
seq-scan-and-sort to an index scan (3.49 ms → 0.05 ms), the tags preload
goes from 0.77 ms to 0.01 ms, and the home page's published-article count
goes from 1.57 ms to 0.64 ms. The default feed sort (popularity) is
unchanged — it orders on a computed expression, so it reads and sorts the
published set regardless.

- **The dashboard's payments page paid up to two item lookups per row** —
  the `/dashboard/payments` row reads `payment.article` (then
  `article.author`, for the title link) or `payment.collection`, and both
  are memo-decoded `find_by`s on the memo uuid — plain lookups, not
  associations, so the relation's `includes(:currency)` cannot cover them.
  Each page load therefore issued an articles SELECT and an author SELECT
  (or a collections SELECT) per row. `Payment.prime_memo_items!` now decodes
  the page's memos in memory and batch-loads the referenced items — one
  articles SELECT with the authors preloaded and one collections SELECT,
  skipped entirely when no row references that kind — and the primed hashes
  answer `Payment#article` / `#collection` for the page; payments that were
  never primed (single-item surfaces, other callers) keep the live lookup.

### Dependencies

`ransack` 4.4.1 → 5.0.0 (#2128, now locked 6.0.0). Also bumped since the
release: lexxy 0.9.31 → 1.0.1 (crossed 1.0, #2157), posthog-rails 3.18.4 →
3.19.1, pagy 43.6.2 → 43.8.1, sqlite3 2.9.6 → 2.10.0, simplecov 1.1.1 →
1.3.2, bootsnap 1.25.0 → 1.26.0, aws-sdk-s3 1.229.0 → 1.233.2,
image_processing 2.0.3 → 2.2.0, mission_control-jobs 1.2.0 → 1.3.1,
selenium-webdriver 4.48.0 → 4.51.0.

Bundled into one lockfile update (supersedes #2191 and #2192): aws-sdk-s3
1.233.2 → 1.235.0, sqlite3 2.10.0 → 2.10.1, posthog-rails 3.19.2 → 3.19.6,
pghero 4.0.1 → 4.1.0, mailjet 1.8.3 → 1.9.0, rubocop 1.92.0 → 1.92.1.

The Ruby 4.0.9 upgrade's bundle (#2206) carried omniauth 2.1.4 → 2.3.1
(#2200) plus omniauth-oauth2 1.9.0 → 1.10.0, json 2.21.2 → 3.1.0 (the pin
lift above), aws-sdk-s3 1.235.0 → 1.236.0 and lexxy 1.0.1 → 1.0.2.

The 2026-11-03 Dependabot batch: annotaterb 4.25.0 → 4.26.0 (#2212),
selenium-webdriver 4.51.0 → 4.52.0 (#2213), lexxy 1.0.2 → 1.0.3 (#2214),
aws-sdk-s3 1.236.0 → 1.237.0 (#2215), addressable 2.9.0 → 2.9.1 (#2216).

The 2026-11-04 bundle update: **Rails 8.1.4 → 8.1.4.1**, **grover 1.2.10 →
2.0.0 (major)**, posthog-rails 3.19.6 → 3.20.0, posthog-ruby 3.28.4 →
3.29.0, solid_queue 1.7.0 → 1.7.2, noticed 3.1.0 → 3.1.1, rubocop 1.92.1 →
1.92.2, addressable 2.9.1 → 2.9.2, nokogiri 1.19.6 → 1.19.7, kaminari
1.3.1 → 1.3.2, and transitive bumps (bls12-381 0.5.0, httpclient 2.10.0,
h2c 0.4.0, net-scp 4.2.1, net-sftp 4.1.1, msgpack 1.8.7). The full suite
runs green on grover 2.

The 2026-11-10 Dependabot round was bundled twice. The first bundle (#2245,
lockfile-identical to the union of the three open Dependabot PRs) carried
aws-sdk-s3 1.237.0 → 1.238.0 (#2242), grover 2.0.0 → 2.0.1 (#2241) and
posthog-rails 3.20.0 → 3.20.4 (#2240), with aws-partitions 1.1303.0,
aws-sdk-core 3.265.0, aws-sdk-kms 1.140.0, posthog-ruby 3.30.2 and
irb 1.19.0 transitively.

The second bundle (#2247) was a conservative update — a plain `bundle
update` also dragged minitest 6.1.0 and prism 2.x in through the shared
graph, so they stay locked — carrying aws-sdk-s3 1.238.0 → 1.240.0,
kaminari 1.3.2 → 1.3.3, lexxy 1.0.3 → 1.0.4, pagy 43.8.1 → 43.8.2,
posthog-rails 3.20.4 → 3.22.0, ransack 6.0.1 → 6.1.0 and rubocop-ast
1.50.0 → 1.51.0, with aws-sdk-core 3.266.0 and posthog-ruby 3.32.1
transitively (rubocop-ast's prism floor moved from `~> 1.7` to `>= 1.7`).

The 2026-11-17 Dependabot round landed as three separate PRs (#2266–#2268)
rather than one bundle, but the resulting lockfile is identical to the union
of the three: posthog-rails 3.26.0 → 3.26.4 with posthog-ruby 3.32.1 →
3.34.1, aws-sdk-s3 1.240.0 → 1.242.0 with aws-sdk-core 3.266.0 → 3.268.0,
aws-sdk-kms 1.140.0 → 1.143.0 and aws-partitions 1.1303.0 → 1.1305.0, and
puma 8.0.2 → 8.0.3.

The 2026-11-19 round landed as omniauth 2.3.1 → 2.4.1 (#2276) and puma
8.0.3 → 8.1.1 (#2275). The 2026-11-22 round landed as three separate PRs
rather than one bundle — kramdown 2.5.2 → 2.6.1 (#2280), puma 8.1.1 → 8.1.2
(#2282) and aws-sdk-s3 1.242.0 → 1.243.0 (#2283), with aws-sdk-core
3.268.0 → 3.271.0, aws-sdk-kms 1.143.0 → 1.145.0 and aws-partitions
1.1305.0 → 1.1309.0 transitively. The kramdown bump was the one with teeth
— 2.6 raises where 2.5 rendered — and its nested-depth crash fix is under
Crash fixes above.

The 2026-11-23 round landed as five separate PRs (#2291–#2295):
ransack 6.1.0 → 6.1.1 with connection_pool 3.0.2 → 3.0.3 transitively
(#2291), bootsnap 1.26.1 → 1.26.2 (#2292), omniauth 2.4.1 → 2.4.2 with
rack 3.2.8 → 3.2.9 transitively (#2293), selenium-webdriver 4.52.0 →
4.53.0 (#2294, dev) and pagy 43.8.2 → 43.8.5 (#2295).

The 2026-11-24 round landed as two separate PRs: aws-sdk-s3 1.243.0 →
1.245.1 with aws-sdk-core 3.271.0 → 3.272.0 and aws-partitions 1.1309.0 →
1.1311.0 transitively (#2298), and posthog-rails 3.26.4 → 3.26.6 with
posthog-ruby 3.34.1 → 3.34.3 transitively (#2301).

The 2026-11-25 round landed as three separate patch bumps: image_processing
2.2.0 → 2.2.1 (#2299) and 2.2.1 → 2.2.2 (#2308), and ransack 6.1.1 → 6.1.2
(#2309). A fourth Dependabot PR from the same day, mixin_bot 3.0.2 → 3.0.3
(#2300), was closed unmerged, so the gem stays locked at 3.0.2.

### Tooling and docs corrections

- `MixinPreOrder` gained a test pinning the `ensure_payer_mixin` backstop: a
  payer without a Mixin authorization (e.g. a legacy fennec/mvm_eth user) is
  rejected with "must from Mixin". The controllers redirect those users at
  `ensure_payment_method!`, but `pre_order[type]` is client-supplied, so the
  validation is the only server-side guarantee on any other construction path.
- `docs/how-to/deploy-with-kamal.md` corrected against the real deployment:
  app host IP, `Release` (not `Deploy`) as the workflow name,
  `bin/kamal deploy --skip-push`, `KAMAL_REGISTRY_PASSWORD` as a ghcr.io
  login, and the rollback snippet (`workflow_dispatch` takes a branch or tag,
  not a bare SHA).
- `bin/measure-frontend-efficiency` now reports `reduced_motion_rule`
  alongside `motion_reduce_aware`. Motion is gated by one
  `@media (prefers-reduced-motion: reduce)` rule in the token layer, so the
  view-level count alone read as a false gap.
- `AGENTS.md` corrected: Docker Hub image name, `deploy.yml` → `release.yml`.
- `API::RenderingHelper` gained a contract test covering all seven render
  helpers (#2169), pinning the JSON response shape the API returns.
- Ruby 4.0.5 → 4.0.9 across `.ruby-version`, `mise.toml`, the Dockerfile, the
  CI runtime and the docs; the Gemfile constraint loosened to `ruby "~> 4"`
  (#2206).
- The rack-attack throttle tests no longer depend on the counter bucket:
  Rack::Attack keys its counters per `Time.now.to_i / period`, so a request
  landing in the next bucket started a fresh counter and the fixed-count
  admin-login, OAuth-callback and API throttle tests failed whenever their
  requests straddled a boundary. They now drive until the throttle fires
  through a shared helper, asserting the documented minimum was served and
  the throttle does fire (#2187).
- Three untested helpers gained test files: `DashboardHelper`,
  `DesignSystemHelper` and the `HtmlPostProcessor` service (#2188).
- Dev tooling: the `gh-aw` workflow lock and actions were upgraded, and
  OpenSpec skill definitions were added under `.agents/skills/`.
- Integration tests sign in through the real OAuth callback (#2233).
  `IntegrationTestCase#sign_in` wrote `session[:current_session_id]` between
  requests, but in an integration test `session` wraps the *last* request's
  env, so the write never reached the cookie jar and every signed-in
  integration test silently ran as a guest. `sign_in` now drives the real
  mixin callback in OmniAuth test mode (pre-creating the bound
  `UserAuthorization`), and raises loudly if the callback does not produce a
  session, so a silently-broken sign-in can never happen again. Three tests
  that were passing vacuously as guests now exercise their real branches.
- `agent.project.yaml` added — an agent-facing repo manifest (stack, command
  entry points, review rubric, and merge gates) for the automation agents
  that work in this repository.
- `Admin::WalletsController` gained controller tests (#2238), covering all
  three actions through both wallet-resolution paths — the platform wallet
  (QuillBot client_id) and a `MixinNetworkUser` wallet (`mixin_api` stubbed
  at class level, since the controller loads the record itself) — plus the
  pagination `has_next` behavior on full and short pages and the raise on an
  unknown `wallet_id`. Writing the lookup test surfaced a small dedupe:
  `load_wallet` ran `MixinNetworkUser.find_by` twice per request (once for
  the truthiness check, then again for the value); it now finds once and
  chains `mixin_api` (2 → 1 lookups, pinned by capturing the
  `sql.active_record` stream directly — the duplicate hid behind the
  statement cache, whose events `assert_queries_match` skips as cached).
  Also fixed the raise message typo ("Wallet nof found"), which the message
  assertion pins.
- `Admin::LoginController` and `Admin::OverviewController` gained controller
  tests (#2239). The credential path is covered both ways — a valid password
  signs in, a wrong password and an unknown name are rejected without
  signing in, logout clears the session — using purpose-built
  `Administrator`s, because the shared fixture's `password_digest` is not a
  real bcrypt hash. The overview render is wrapped in the quill-bot stub its
  view needs: it resolves
  `admin_wallet_safe_outputs_path(QuillBot.api.client_id)`, and an unstubbed
  `client_id` is nil in the test env, so the route helper raises.
- `PagesController` gained its first tests (#2248): `/fair` and `/rules`
  render 200 with their i18n headings under the public layout.
- `Admin::OrdersController`, `Admin::PaymentsController` and
  `Admin::StatisticsController` gained controller tests (#2251) — the last
  three untested admin controllers. Each index pins the `order_by`
  allow-list fallbacks through `allowed_param` (including the unknown-value
  fallback) and its own filter semantics (buyer/payer and state for orders
  and payments, orders' item type/id, and the statistics STI type filter).
  Ransack OR-query matching and the show actions are covered for orders and
  payments only — statistics has just an `index`. Because the shipped
  fixtures for all three tables are near-empty and the index partials
  dereference `currency.icon_url` or `datetime` unguarded, each setup wipes
  them; orders and payments rebuild well-formed records via the shared
  commerce helpers, while statistics creates real `DailyStatistic` rows.
- `Users::SubscribeUsersController` and `Users::SubscribeByUsersController`
  gained controller tests (#2252) — the last untested non-base controllers:
  the public following/followers modals on a user profile
  (`/users/:user_uid/subscribe_users` and
  `/users/:user_uid/subscribe_by_users`). Each pins its list direction
  (including the negative case), the most-recent-first order, the 404 on an
  unknown uid, pagination, and the selected user's profile page meta. The
  viewer-relative `ViewerActionSets#ids_for` preload is covered both ways: a
  signed-in viewer gets their subscribed user ids, a guest gets an empty Set —
  pinned with `capture_queries` assertions that no standalone
  `SELECT FROM "actions"` appears, since the list itself JOINs actions and the
  subscribe-button partial short-circuits on `current_user.blank?` before ever
  consulting the per-row check.
- The system suite's `after_run` chromedriver-log hook no longer crashes the
  CI job (#2259). Minitest runs `after_run` blocks at exit via `&:call`, long
  after the file's top-level frame is gone, so the hook's `return` raised
  `LocalJumpError` and failed the whole job after the tests themselves had
  passed — first observed on the posthog-rails bump, the first PR whose
  runner could execute the browser suite. `next` keeps the same early-exit
  semantics inside a block.
- `API::BaseController` gained a test suite pinning its auth and error
  contract (#2260): token authentication through the real `/api` routes, the
  full `rescue_from` matrix via a test-only probe controller, and the token
  `last_request_at` audit. Writing it immediately caught a dead handler —
  `rescue_from` matches bottom-up, so the `StandardError` handler declared
  after `Pundit::NotAuthorizedError` shadowed it and a Pundit denial rendered
  a 500 leaking Pundit's internal message instead of the declared 403. The
  Pundit handler moved below `StandardError`; no live path changes.
- The pagination `?page=` guard gained a dedicated test suite
  (`test/controllers/concerns/coerces_pagination_params_test.rb`). The
  `CoercesPaginationParams` concern that fixed the `Pagy::OptionError` 500s
  (#2163) had no dedicated tests — its behaviour was already pinned
  end-to-end by the `/articles` and admin pagination regression tests — so
  a probe controller now pins the mechanism-level contract: `0`, `-3`,
  `abc`, empty, over-bigint and over-`MAX_PAGE` values coerce to 1 in both
  `params` and `request.GET` (the source Pagy reads), while in-range values
  including the `MAX_PAGE` boundary and an absent param pass through
  untouched — plus end-to-end requests against the real `/articles` index.
  The coercion tests fail with the concern's `before_action` disabled.

### specs/011-comprehensive-ui-refactor

#### Design system foundation

Quill now has a single, well-maintained design system. Open `/design-system`
in development (or as an Administrator in production) to see every token and
every primitive in one place.

**New shared primitives** (`app/views/shared/_*.html.erb`, all wrapped in
`UiHelper`):

- `render_button` (`_button.html.erb`) — five variants × three sizes; icon-first.
- `render_chip` (`_chip.html.erb`) — topic / price / status / reward.
- `render_list_row` (`_list_row.html.erb`) — Minimal List row used by feed /
  search / author profile / collection.
- `render_value_note` (`_value_note.html.erb`) — text-only muted-amber reward
  figure (never a filled badge, per brand spec).
- `render_notification_card` (`_notification_card.html.erb`) — inbox card
  + real-time toast.
- `render_skeleton` (`_skeleton.html.erb`) — loading placeholder.
- `render_state_empty` (`_state_empty.html.erb`) — empty/error state block;
  used by every error page.
- `render_table` (`_table.html.erb`) — generic data table; replaces bespoke
  dashboard + admin tables.

**New tooling**:

- `bin/lint-design-system` — Ruby static analyzer that walks every view +
  helper + Stimulus controller + stylesheet and enforces the design-system
  contracts DS001–DS013. Wired into `bin/ci` (CI) and `bin/rubocop`
  (developer workflow). Only `:error` and `:warning` severities block.
- `bin/perf-baseline-capture` — captures `bin/measure-frontend-efficiency`
  output to `specs/011-comprehensive-ui-refactor/perf/` for regression
  detection.
- `lib/design_system/{lint,primitives,violation}.rb` — the design-system
  core. `DesignSystem::Primitives::Registry` is populated from a directory
  scan of `app/views/shared/_*.html.erb`, so the registry and the
  filesystem never drift.

**Token layer** (`app/assets/stylesheets/application.tailwind.css`):

- 8pt spacing scale (`--gap-xs/sm/md/lg/xl/2xl`)
- Brand-spec radii (`--radius`, `--radius-lg`, `--radius-full`)
- Container / measure / gutter variables
- `--ring` focus-ring token
- `--coin-*` payment-asset marks
- New `@utility` rules: `reward-text`, `focus-ring`, `scrollbar-thin`,
  `content-prose`

**Routes**:

- `GET /design-system` → `DesignSystemController#show` (development-only;
  production requests are redirected to `root_path` with status `:not_found`).

**Snapshots**:

- `docs/superpowers/specs/opendesign-011/` — frozen copy of the OpenDesign
  brand spec + 9 HTML prototypes + style.css. The live source-of-truth
  remains the OpenDesign project; the snapshot is for diffability.

#### Layout refresh

- `app/views/layouts/admin.html.erb` — body class switched to design-system
  base (`min-h-screen bg-base-100 text-base-content`).
- `app/views/errors/{not_found,internal_server_error,not_acceptable,unprocessable_entity}.html.erb`
  — rewritten to use `render_state_empty` + `render_button` (serif display
  headline, neutral palette, accent CTA).
- `app/views/pages/fair.html.erb` — Stats page refactored: editorial
  header (`PLATFORM` eyebrow + serif headline + subhead), stat cards in
  `rounded-[14px]` containers, transfers list in a bordered section.
- `app/views/pages/rules.html.erb` — Long-form content page matched to
  the same header pattern; body wrapped in the existing `prose-article`
  utility.
- `app/views/transfers/stats.html.erb` — Stat cards refactored to use
  `render_value_note` + `bg-base-200` token; the six `bg-[#F4F4F4]`
  arbitrary-value cells (DS001 violations) are gone.
- New i18n keys (`ds_platform_label`, `ds_fair_subhead`,
  `ds_transfers_heading`, `ds_transfers_last_n`, `ds_rules_subhead`) in
  `config/locales/views.{en,ja,zh-CN}.yml`.

#### Documented follow-up

The foundation is in place; mechanical migration of all 116 raw `<button
class="btn btn-*">` and 16 raw `<table>` occurrences across the rest of the
app is tracked as `DS005` / `DS007` violations by `bin/lint-design-system`.
Each is a single, well-defined refactor — see the lint output and
`specs/011-comprehensive-ui-refactor/contracts/lint-rules.md` for the
target. The design system entry point renders every primitive so the
migration destination is unambiguous.