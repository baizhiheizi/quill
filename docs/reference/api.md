# HTTP API reference

The JSON API is mounted at `/api`. See [`config/routes/api.rb`](../../config/routes/api.rb) for its endpoints and [`test/controllers/api/`](../../test/controllers/api/) for request coverage.

## Authentication

Create a token under [Dashboard → Account → Access tokens](https://quill.im/dashboard/account#account-access-tokens) and send it in the `X-Access-Token` header:

```http
GET /api/articles HTTP/1.1
Host: quill.im
X-Access-Token: YOUR_TOKEN
```

[`API::BaseController`](../../app/controllers/api/base_controller.rb) resolves non-deleted tokens and records their last request. A missing, invalid, or revoked token is treated as anonymous on public endpoints and returns `401` where authentication is required.

## Endpoints

### List articles

`GET /api/articles` returns an array of articles with metadata and `partial_content` where available.

- With `author_id`, it lists that author's published articles, or returns `404` for an unknown author. Responses expose the author's Mixin UUID as `author.avatar_seed`; pass that value here.
- With a token and no `author_id`, it lists only the token owner's articles, including drafts.
- Without either, it lists all published articles.

A token therefore narrows the catalogue. To search everything published, leave the token out or pass `author_id`. Signed-in listing applies two-way user blocking.

| Param | Type | Notes |
| --- | --- | --- |
| `author_id` | Mixin UUID | Filter to one author's published articles |
| `order` | `asc` or `desc` | Sort by `created_at`; defaults to popularity |
| `offset` | Non-negative integer or ISO 8601 timestamp | Skip rows by count, or filter `created_at` at or after the timestamp for `asc` and before it for `desc`. Timestamp offsets are ignored by the popularity sort, and an unparseable timestamp applies no filter. |
| `limit` | Non-negative integer | Defaults to 20 for missing or invalid values; capped at 100 |
| `query` | Text | One case-insensitive substring, trimmed and capped at 64 characters, matched against title, intro, or tag name. It is not split on commas. |

Example: `GET /api/articles?limit=5&order=desc&query=BTC`.

### Show an article

`GET /api/articles/:uuid` returns `404` for an unknown UUID or an article denied by [`ArticlePolicy#show?`](../../app/policies/article_policy.rb), including drafts. A visible response can include the `partial_content` preview.

The [JSON template](../../app/views/api/articles/show.json.jbuilder) includes full `content` (rendered HTML) only when `Article#authorized?` is true: for a published free article, for its author, or for a signed-in viewer who bought the article or holds access through a collection that contains it. A token alone does not unlock someone else's paid article.

### Create an article

`POST /api/articles` requires a valid token and a JSON body. Nest the article fields under `article` and keep `tag_names` at the top level:

```json
{
  "article": {
    "title": "Article title",
    "content": "<p>Example article body.</p>",
    "intro": "A short introduction.",
    "price": 0,
    "asset_id": "c6d0c728-2624-429b-8e0d-d9d19b6592fa"
  },
  "tag_names": ["BTC", "Blockchain"]
}
```

The action saves the article, applies the tags, then publishes it when `article.may_publish?` is true. A new article with both `title` and `content` is published immediately; one missing either stays `drafted`. Success returns `201` with `{ "uuid": "…" }`.

Keep `content` nested. Rails wraps flat JSON fields for columns such as `title`, `intro`, `price`, and `asset_id`, but `content` is an ActionText association, so a flat body silently loses it: the article is saved as a draft and the request still returns `201`.

| Field | Notes |
| --- | --- |
| `article.title` | Up to 64 characters; required to publish |
| `article.content` | Rich-text body as HTML. Markdown is stored as plain text, not converted. Required to publish. |
| `article.intro` | Summary derived from the body when omitted, truncated to 140 characters |
| `article.price` | Decimal in units of the asset (BTC, for example, rather than satoshis). `0` makes the article free. When omitted, the currency's minimum price (about $0.10) is used; a lower positive price is invalid. |
| `article.asset_id` | One of [`supported_assets`](../../config/settings.yml); defaults to BTC |
| `tag_names` | Optional array of tag names; missing tags are created by [`CreateTagService`](../../app/services/create_tag_service.rb). Send an array, not a string. |

### Check user activity

`GET /api/valid_user_filter?user_id=MIXIN_UUID` returns `{ "approved": true }` when the user has a published article or a positive sum of paid or completed payments. A missing or unknown user returns `false`. Add `type=recent` to restrict both checks to the last week.

### Catch-all

`GET /api` and unmatched API paths return `404` from `API::HomeController`.

## Avatars

The `author` object in article responses and in the session-authenticated [article reference picker](../../app/views/article_references/index.json.jbuilder) exposes:

| Field | Meaning |
| --- | --- |
| `avatar` | Uploaded avatar URL, or the authorization's stored avatar URL; otherwise `null` |
| `avatar_seed` | The author's Mixin UUID (`mixin_uuid`), used to choose a stable placeholder color |
| `avatar_initials` | Uppercased first grapheme of up to two name words, or `?` for a blank name |

When `avatar` is `null`, render a local initials placeholder using the seed and initials, as [`shared/_avatar`](../../app/views/shared/_avatar.html.erb) does. Bot notifications can use `User#avatar_url` for a fetchable platform-icon fallback. Quill does not request generated avatars from an external service.

## Avatars

Author objects in article responses (`GET /api/articles`, `GET /api/articles/:uuid`, and the article-references picker) expose avatar state explicitly:

| Field | Meaning |
|-------|---------|
| `author.avatar` | Image URL (ActiveStorage upload, else the OAuth `avatar_url`), or `null` when the author has no real avatar image |
| `author.avatar_seed` | The author's `mixin_uuid` — seed for deterministic client-side placeholders |
| `author.avatar_initials` | Initials computed from the author name (first grapheme of each of the first two words), for placeholder rendering |

There is **no external avatar-generation fallback**: no field ever contains a third-party generated-avatar URL (e.g. multiavatar). Clients render a missing avatar as an initials placeholder derived from `avatar_seed` + `avatar_initials` — the same rule the web UI uses in `app/views/shared/_avatar.html.erb` (initials on a background color deterministically derived from `mixin_uuid`, so the same user always gets the same color). Server contexts that require a fetchable image URL (bot notification icons, share cards) fall back to the platform icon asset instead.

## Errors

[`API::RenderingHelper`](../../app/controllers/concerns/api/rendering_helper.rb) returns a JSON object with a `message` key. The value is usually a string; failed article validations use the `errors.full_messages` array.

| Status | When |
| --- | --- |
| `401` | Authentication required |
| `403` | Pundit authorization raised a denial |
| `404` | Resource missing or article not visible, unknown `author_id`, or the API catch-all |
| `422` | Validation or other unprocessable-entity error. Failed article validation returns the `errors.full_messages` array. |
| `500` | Anything not mapped above. This includes a non-JSON request missing the `article` key. Production masks the message as `"Internal server error"`. |

For an API change, use `API::BaseController`, opt into `authenticate_user!` where required, and keep article visibility and body authorization separate. In request tests, inherit `IntegrationTestCase` and authenticate with `api_headers(access_tokens(:reader_token))`. Update those tests for any contract change.
