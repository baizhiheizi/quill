# Design system reference

Quill's UI is built from tokens in [`application.tailwind.css`](../../app/assets/stylesheets/application.tailwind.css) and shared ERB primitives in [`app/views/shared/`](../../app/views/shared/), each reached through an [`UiHelper`](../../app/helpers/ui_helper.rb) wrapper. [`bin/lint-design-system`](../../bin/lint-design-system) checks these contracts with the rules in [`lib/design_system/lint.rb`](../../lib/design_system/lint.rb). The live reference page is at `/design-system` outside production.

## Tokens

| Kind | Source | How to use |
| --- | --- | --- |
| Color | FlyonUI themes `quill` and `quill-dark`, plus the `@theme` block | `bg-base-100` (page), `bg-base-200` (surface), `border-base-300`, `text-base-content` and `text-base-content/60` (muted), `bg-primary` / `text-primary` / `text-accent`, `text-reward`, `bg-success`, `bg-warning`, `bg-error` |
| Type | `@theme` font stacks | `font-display` for headlines, `font-sans` for UI and body, `font-mono` for numerals and metadata |
| Radius and spacing | `:root` custom properties | `--radius`, `--radius-lg`, `--gap-*`, `--container`, `--measure`; primitives use `rounded-[10px]` and `rounded-full` |
| Icons | `@iconify/tailwind4` | `<span class="i-[tabler--moon]"></span>`, or `render_button`'s `icon:` option |

Use tokens through Tailwind utilities rather than raw values in views. Dark mode follows `[data-theme='quill-dark']` and `.dark`. A global `prefers-reduced-motion` block collapses transitions and animations for users who request it.

When adding a color, declare it in an `@theme` block as well as the FlyonUI theme. Tailwind generates utilities only for names in `@theme`; a value declared only inside a `flyonui/theme` block becomes a custom property scoped to the theme.

Shared utilities defined next to the tokens:

| Utility | Purpose |
| --- | --- |
| `focus-ring` | Keyboard focus outline |
| `prose-article`, `prose-comment` | Typography for article bodies and comments |
| `paywall-fade-mask`, `paywall-fade-zone` | Paid-article preview fade behind the unlock card |
| `reward-text` | Reward figures in `text-reward`; composed by `render_value_note` |
| `tag-chip`, `scrollbar-hide` | Topic chip background and hidden scrollbars |

### Visual rules

- Reserve the `primary` accent for actions, links, focus, and the active navigation item. Keep the rest of the palette neutral.
- Reward and earnings figures are text-only (`text-reward`, `render_value_note`). Never render them as a filled badge (`bg-reward`, `border-reward`).
- Create elevation with `border-base-300` and `base-100` / `base-200` contrast, not shadows.
- Do not combine `font-display` with muted text colors.
- Use Tabler icons through `i-[tabler--*]`. Do not hand-roll inline `<svg>` icons in views.

## Primitives

Consume a primitive through its helper, not by rendering `shared/…` directly or copying its markup.

| Primitive | Helper | Notes |
| --- | --- | --- |
| Button | `render_button(label, variant:, size:, icon:, href:, type:)` | Variants `:primary`, `:secondary`, `:soft`, `:ghost`, `:danger`; sizes `:sm`, `:md`, `:lg`. Renders a link when `href:` is set. |
| Chip | `render_chip(label, kind:)` | Kinds `:topic`, `:price`, `:status`, and the text-only `:reward` |
| Value note | `render_value_note(value, label:, format:)` | Text-only figure; `format:` is `:plain`, `:percent`, or `:currency` |
| State empty | `render_state_empty(icon:, title:, body:, action:, action_href:)` | Empty and error states |
| Modal | `render_modal(title:, backdrop:, classes:, dialog_class:, header:) { … }` | Shared modal shell |
| Dropdown | `render_dropdown(class:, button:) { … }` | Menu shell driven by the `flyonui-dropdown` controller |
| Avatar | `render_avatar(user:, thumb:, class:)` | Image, or an initials placeholder colored from `mixin_uuid` |
| Pagination | `render_pagination(pagy, id:)` | Infinite-scroll footer with a hidden next-page link. Pass `id:` when a page has more than one paginated list. |
| Loading and empty | `render_loading`, `render_empty(text:)` | Inline spinner and empty-list placeholder |
| Time and QR | `render_time_format(datetime:, format:, class:)`, `render_qrcode(url:, image_classes:)` | Browser-local time formatting and QR codes |

List row (`render_list_row`), notification card (`render_notification_card`), skeleton (`render_skeleton`), input (`ui_input`), and card (`ui_card`) are registered and shown on `/design-system`, but no product view uses them yet.

Layout chrome (`_masthead`, `_navbar`, `_tabbar`, `_footer`, `_dashboard_rail`, `_dashboard_tabbar`) and utility partials such as `_frontend_assets` have no wrapper and are rendered directly.

[`DesignSystem::Primitives::Registry`](../../lib/design_system/primitives.rb) derives one entry per `app/views/shared/_*.html.erb` and pairs it with `UiHelper#render_<name>` (or `#<name>` for `ui_input` and `ui_card`). The [registry tests](../../test/libs/design_system/primitives_test.rb) fail when a partial, its wrapper, or the naming convention drift, so keep non-primitive helpers out of `UiHelper`.

## Lint rules

`bin/lint-design-system` scans views, JavaScript, helpers, and stylesheets. Add `--list-violations` for JSON output or `--phase a|b|c|d` to scope the scan. CI fails on `error` and `warning` findings; `info` is informational.

| Rule | Severity | Flags |
| --- | --- | --- |
| DS001 | error | Raw hex color outside the token layer (see note below) |
| DS002 | error | Inline `<svg>` in a view, apart from the procedural cover art |
| DS003 | error | Leftover `tag-style-0`…`tag-style-5` classes |
| DS004 | error | `bg-reward` or `border-reward` |
| DS005 | error | Raw `btn btn-*` markup instead of `render_button` |
| DS006 | error | Raw `chip chip-*` markup instead of `render_chip` |
| DS007 | warning | Raw `<table>` in a view |
| DS008 | warning | Literal `border-radius` in a stylesheet other than the token layer |
| DS009 | warning | `font-display` on a line that also mutes the text color |
| DS010 | info | A Tabler icon slug seen for the first time in the run; confirm it exists in `@iconify-json/tabler` |
| DS011 | error | Raw `<input class="input">` instead of `ui_input` |
| DS012 | error | Raw `.modal` markup instead of `render_modal` |
| DS013 | error | Raw `.dropdown` markup instead of `render_dropdown` |
| DS014 | error | `render "shared/<primitive>"` outside `app/views/shared/` when a wrapper exists |

For DS005, DS006, and DS011–DS013, a line that calls the helper is exempt.

**DS001 currently reports nothing.** The scanner strips everything from the first `#` on a line before matching, which removes the hex literal it looks for. Treat the token rule as a reviewed convention until the rule is repaired.

`ALLOWLIST` at the top of `lib/design_system/lint.rb` exempts legacy files. A string value exempts the whole file; `{ rules: %w[DS005], reason: "…" }` exempts only the named rules. Every entry needs a reason and an existing path. Remove an entry in the change that makes the file comply.

## Add or change a primitive

1. Register the token in `application.tailwind.css`, or create `app/views/shared/_<name>.html.erb` with a `UiHelper#render_<name>` wrapper, before using it.
2. If a rule should catch misuse, add it to `lib/design_system/lint.rb` in the same change and cover it in [`test/libs/design_system/lint_test.rb`](../../test/libs/design_system/lint_test.rb).
3. Show it on the reference page: add a `render_design_system_section` to [`app/views/design_system/index.html.erb`](../../app/views/design_system/index.html.erb) with an example partial.
4. Verify with `bin/lint-design-system` and `bin/rails test test/libs/design_system test/helpers/ui_helper_test.rb test/controllers/design_system_controller_test.rb`.
