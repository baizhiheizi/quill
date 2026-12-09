# Content storage

Quill is the source of truth for published articles. Bodies and their history live in PostgreSQL; ActiveStorage manages media. Publishing does not upload an article to a permanence network, and reading does not depend on such a network.

## What is stored where

| Data | Storage |
| --- | --- |
| Article metadata and pricing | `articles` |
| Rich-text body | `action_text_rich_texts`, written by `article.content=` |
| Legacy Markdown body | `articles.legacy_markdown_content`, read when the rich-text body is blank |
| Content history | `article_snapshots.raw`, a JSON payload with the rendered `content` and its SHA3-256 `digest` |
| Inline images, cover, and poster | ActiveStorage attachments and blob metadata in PostgreSQL; file bytes in the configured [storage service](../../config/storage.yml) |

## Read and write paths

[`RichTextContent`](../../app/models/concerns/rich_text_content.rb) selects the renderer. The web reader uses `content_as_html` (full rendering); the [API](../reference/api.md#show-an-article) and [`ArticleSnapshot`](../../app/models/article_snapshot.rb) use `content_body` (default rendering). Preserve both ActionText and legacy Markdown behavior when changing rendering or preview logic.

[`Article#should_generate_snapshot?`](../../app/models/article.rb) snapshots non-draft saves that change the body, title, intro, or `published_at`. The first publish sets `published_at` and queues the publication notification. A missing poster is generated on demand: `poster_url` enqueues [`Articles::GeneratePosterJob`](../../app/jobs/articles/generate_poster_job.rb), which fetches a Grover render and attaches it as `poster`.

## Publishing boundary

Quill removed Arweave publishing and Mirror.xyz import in [#1582](https://github.com/baizhiheizi/quill/pull/1582). The [table-drop migration](../../db/migrate/20260611052000_drop_arweave_transactions.rb) remains as schema history. If a future change introduces an external mirror, update this contract with what is stored, when it is copied, and how Quill serves articles when the mirror is unavailable.
