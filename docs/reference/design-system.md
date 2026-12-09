# Design system reference

> **30-second summary:** Every view consumes one design system: tokens live in `app/assets/stylesheets/application.tailwind.css`, primitives are ERB partials in `app/views/shared/` wrapped by `UiHelper` (`render_button`, `render_chip`, …), and `bin/lint-design-system` (rules DS001–DS014 in `lib/design_system/lint.rb`) fails CI on violations. The dev-only reference page at `/design-system` renders the live primitives. No view declares a new hex literal, hand-rolls an SVG icon, or re-implements a primitive's markup.

## Tokens

Tokens are declared once in the FlyonUI `quill` / `quill-dark` themes (and the `@theme` block) in `application.tailwind.css`. Consume them through Tailwind utilities — never raw values in views.

### Color

| Role | Light | Dark | Tailwind utilities |
|------|-------|------|--------------------|
| Page background | `#ffffff` | `#111111` | `bg-base-100` |
| Raised surface | `#fafafa` | `#181818` | `bg-base-200` |
| Border / hairline | `rgba(0,0,0,.08)` | `rgba(255,255,255,.10)` | `border-base-300` |
| Foreground | `#111111` | `#f2f2f2` | `text-base-content` |
| Muted meta | 55–60% foreground | 55–60% foreground | `text-base-content/60` |
| Accent (actions, links, focus, active nav — ≤ 2 per screen) | `#3355ff` | `#6b84ff` | `bg-primary`, `text-primary`, `text-accent` |
| Reward (early-reader % / earnings) | `#92661c` | `#d9a653` | `text-reward` only — **never `bg-reward` or `border-reward`** |
| Success / warning / error | `#22c55e` / `#e19b64` / `#f3463f` | same | `bg-success`, `bg-warning`, `bg-error` |

The reward tint is text-only by brand rule: reward figures render as muted-amber text (`render_value_note`, chip kind `:reward`), never as a filled badge. The palette is near-grayscale with the one cobalt accent reserved for actions; elevation comes from borders and `base-100`/`base-200` contrast, not shadows.

Coin brand marks (`--coin-btc`, `--coin-eth`, `--coin-xin`, `--coin-pusd`) are the only raw hex literals allowed outside the token layer, alongside `<meta name="theme-color">` attributes.

### Typography

| Role | Fonts | Tailwind |
|------|-------|----------|
| Display (headlines, titles, wordmark) | Newsreader, Noto Serif SC | `font-display` |
| Body + UI (default) | Inter, Noto Sans SC | `font-sans` |
| Mono (meta, numerics) | Roboto Mono, JetBrains Mono | `font-mono` |

CJK fallbacks lead the stacks after the first font so Chinese/Japanese copy stays legible. Body copy inherits `--font-sans`; article body uses the `prose-article` utility, with `font-display` headings inside it.

### Radius, spacing, motion

- **Radius:** FlyonUI tokens `--radius-selector: 1rem`, `--radius-field: 0.5rem`, `--radius-box: 0.75rem`; primitives default to `rounded-[10px]` (buttons), `rounded-[14px]` (large), `rounded-full` (pills, avatars). No literal `border-radius:` outside the token layer (DS008).
- **Spacing:** 8pt grid (`gap-2`/`gap-3`/`gap-5`/`gap-8`/`gap-14`/`gap-24`); content container `max-w-[1120px]`; reading measure `max-w-[68ch]`.
- **Motion:** default ease `cubic-bezier(0.2, 0.8, 0.2, 1)`; `120ms` hover, `200ms` modal/dropdown open.

### Icons

Tabler icons only, via `@iconify/tailwind4`: `<span class="i-[tabler--moon]"></span>` or `render_button …, icon: "lock-open"`. Hand-rolled inline `<svg>` icons in views are banned (DS002; allowlisted exceptions are procedural cover art and vendor internals).

## Primitives

Each primitive is backed by exactly one partial in `app/views/shared/`; views must consume it through its `UiHelper` wrapper, never by rendering the partial directly (DS014) or copying its markup (DS005/DS006/DS011–DS013). `app/views/shared/` itself is exempt — composing primitives there is the implementation, not a consumer bypass.

| Primitive | Partial | Helper | Notes |
|-----------|---------|--------|-------|
| Button | `_button.html.erb` | `render_button(label, variant:, size:, icon:, href:, type:)` | Variants `:primary` `:secondary` `:soft` `:ghost` `:danger`; sizes `:sm` `:md` `:lg`; renders `<a>` when `href:` is set |
| Chip | `_chip.html.erb` | `render_chip(label, kind:)` | Kinds `:topic` (neutral), `:price` (solid pill), `:status` (outlined), `:reward` (text-only) |
| List row | `_list_row.html.erb` | `render_list_row(article, **opts)` | The Minimal List row shared by feed, search, author profile, collections |
| Value note | `_value_note.html.erb` | `render_value_note(value, label:, format:)` | Text-only reward/earnings figure; never a filled badge |
| Notification card | `_notification_card.html.erb` | `render_notification_card(event, unread:)` | Inbox rows and toasts |
| Skeleton | `_skeleton.html.erb` | `render_skeleton(width:, height:, rounded:)` | Loading placeholders |
| State empty | `_state_empty.html.erb` | `render_state_empty(icon:, title:, body:, action:, action_href:)` | Empty and error states |
| Modal | `_modal.html.erb` | `render_modal(...) { }` | Single source of truth for every modal |
| Dropdown | `_dropdown.html.erb` | `render_dropdown(button:) { }` | Single source of truth for every dropdown |
| Input | `_ui_input.html.erb` | `ui_input(form, field, …)` | Form fields |
| Card | `_ui_card.html.erb` | `ui_card(...) { }` | Raised surfaces |
| Avatar | `_avatar.html.erb` | `render_avatar(user:, thumb:, class:)` | Initials placeholder fallback — see [HTTP API → Avatars](./api.md#avatars) |
| Pagination / loading / empty | `_pagination`, `_loading`, `_empty` | `render_pagination`, `render_loading`, `render_empty` | Infinite-scroll chrome |
| Time format / QR code | `_time_format`, `_qrcode` | `render_time_format`, `render_qrcode` | Relative time, deposit QRs |

Layout chrome (`_masthead`, `_dashboard_rail`, `_dashboard_tabbar`, `_tabbar`, `_footer`) consumes the same tokens; the dashboard rails are the desktop/mobile navigation for the author surfaces.

## Lint rules (`bin/lint-design-system`)

Implemented in `lib/design_system/lint.rb`; one violation per line as `file:line: rule: message`. CI fails on `error` and `warning` severities; `DS010` is informational.

| Rule | Severity | Catches |
|------|----------|---------|
| DS001 | error | Raw hex color outside the token layer / coin-brand allowlist |
| DS002 | error | Hand-rolled `<svg>` icon in a view (outside the allowlist) |
| DS003 | error | `tag-style-0`…`tag-style-5` class remnant |
| DS004 | error | `bg-reward` / `border-reward` (reward is text-only) |
| DS005 | error | Raw `<button class="btn btn-primary">` — use `render_button` |
| DS006 | error | Raw `<span class="chip chip-*">` — use `render_chip` |
| DS007 | warning | Raw `<table>` in a view outside the allowlist |
| DS008 | warning | Literal `border-radius:` value outside `:root` |
| DS009 | warning | `font-display`/`font-mono` combined with muted chrome colors |
| DS010 | info | New `i-[tabler--*]` slug (confirm it exists in `@iconify-json/tabler`) |
| DS011 | error | Raw `<input class="input">` — use `ui_input` |
| DS012 | error | Raw modal markup — use `render_modal` |
| DS013 | error | Raw dropdown markup — use `render_dropdown` |
| DS014 | error | Direct `render "shared/<primitive>"` bypassing the `UiHelper` wrapper |

Allowlist entries live at the top of `lib/design_system/lint.rb`, each with a reason. An entry is either a whole-file exemption (`"path" => "reason"`) or rule-scoped (`"path" => { rules: %w[DS005], reason: "…" }`) — prefer rule-scoped so the rest of the rules still apply. Removing an entry is deliberate: it should land with the migration that makes the file comply.

## Adding a token or primitive

1. Register the token in `application.tailwind.css` (theme/`@theme` block) or the primitive as a partial in `app/views/shared/` **first**, with a `UiHelper` wrapper — then use it.
2. If the lint should catch misuse, add the rule to `lib/design_system/lint.rb` in the same change.
3. Verify with `bin/lint-design-system` and check the `/design-system` dev page renders it.

## See also

- [HTTP API](./api.md) — avatar fields and API conventions
- [Stimulus controllers](./stimulus-controllers.md) — frontend behaviour patterns
- [AGENTS.md](../../AGENTS.md) — design-system section for contributors
