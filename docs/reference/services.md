# Services reference

Services under [`app/services/`](../../app/services/) compose model operations and queries for controllers and jobs. For a one-shot service, follow the neighboring `.call` examples and put side effects in `#call`.

## Article discovery

[`ArticleVisibility`](../../app/services/article_visibility.rb) owns the shared two-way block filter and query builders. `for(viewer, base:)` returns a chainable article relation; `authors(viewer)` handles author discovery. The 64-character query cap is shared. The [API index](api.md#list-articles), active authors, and the reference picker use these builders directly. The reference picker passes `hide_blocked_authors: false` because it lists existing access.

[`ArticleSearchService.call`](../../app/services/article_search_service.rb) adapts the web feed parameters:

| Param | Behavior |
| --- | --- |
| `query` | Searches title, intro, author name, and tag names. The API has its own narrower field set. |
| `tag` | Case-insensitive tag-name match via Ransack |
| `filter` | Popularity by default; `lately` sorts by publication time, `revenue` by USD revenue, `subscribed` scopes to followed authors or purchased collections, and `bought` lists purchases without the two-way block filter |
| `time_range` | `week`, `month`, or `year` window on `published_at` |
| `current_user` | Viewer used for blocking and the signed-in filters |

Keep discovery independent of locale. Preserve `Article.with_associations` and `User::AVATAR_PRELOADS` where list views and JSON templates consume them. Start with [`test/services/article_visibility_test.rb`](../../test/services/article_visibility_test.rb) and [`test/services/article_search_service_test.rb`](../../test/services/article_search_service_test.rb).

## Rendering and tags

[`MarkdownRenderService`](../../app/services/markdown_render_service.rb) renders legacy Markdown through Kramdown (GFM). [`RichTextRenderService`](../../app/services/rich_text_render_service.rb) renders ActionText. Both use [`HtmlSanitizer`](../../app/services/html_sanitizer.rb) and the iframe allowlist in [`HtmlPostProcessor`](../../app/services/html_post_processor.rb). `:full` adds web-reader formatting and image decoration; the Markdown renderer also resolves legacy blob URLs in that mode. `:default` supplies `content_body` for the API and snapshot digest. See [Content storage](../explanation/content-storage.md).

[`CreateTagService.call(article, tag_names, with_remove: true)`](../../app/services/create_tag_service.rb) reconciles a nonblank tag list, creating missing tags and removing obsolete taggings. Pass `with_remove: false` to add tags without removing existing ones. A blank list is a no-op.

## OAuth sign-in

[`Oauth::SignIn.normalize(omniauth_auth)`](../../app/services/oauth/sign_in.rb) accepts the Mixin OmniAuth hash and extracts the provider, Mixin `user_id`, access token, and profile into an `Oauth::NormalizedIdentity`. `.call(identity:, request_info:)` finds or creates the authorization by `(provider, uid)`, merges the profile and token, then returns the linked user or creates and links one. Existing Messenger profiles refresh their name and biography.

[`Oauth::CallbacksController`](../../app/controllers/oauth/callbacks_controller.rb) owns session creation, analytics, the login notification, and the validated `return_to` redirect. It redirects back with an alert on `Oauth::SignInError` and `MixinBot::RateLimitError`. The token exchange itself goes through the OmniAuth strategy's client, outside the [Mixin API rate gate](mixin-api-gate.md), which wraps the bot and wallet clients.

For signed-in integration tests, use [`IntegrationTestCase#sign_in`](../../test/support/integration_test_case.rb), which drives the real callback in OmniAuth test mode and creates a session cookie. For the sign-in logic itself, see [`test/services/oauth/sign_in_test.rb`](../../test/services/oauth/sign_in_test.rb).

## Settlement and operational alerts

- [`Orders::DistributeService.call(order)`](../../app/services/orders/distribute_service.rb) is the settlement entry point behind `Order#distribute!`. See [Value net](../explanation/value-net.md) for weighting, funding wallets, and retry invariants.
- [`AdminNotificationService.new.text(message)`](../../app/services/admin_notification_service.rb) enqueues a plain-text message to the configured admin Mixin group. It returns early when `admin.group_conversation_id` is absent from Rails credentials.
