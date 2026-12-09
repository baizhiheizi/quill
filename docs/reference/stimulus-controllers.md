# Stimulus controllers reference

[Stimulus](https://stimulus.hotwired.dev/) controllers live in [`app/javascript/controllers/`](../../app/javascript/controllers/). The registration in one of the entry points below determines both the `data-controller` identifier and where the controller is available.

## Bundle boundaries

| Entry point | Loads and registers |
| --- | --- |
| [`application.js`](../../app/javascript/application.js) → [`controllers/index.js`](../../app/javascript/controllers/index.js) | Core controllers used across layouts, including the guest desktop landing. For example, `modal-component` maps to `flyonui_modal_controller.js`. |
| [`reader.js`](../../app/javascript/reader.js) | `photoswipe`, `syntax-highlight`, and `qrcode-component`; skipped on the guest desktop landing |
| [`editor.js`](../../app/javascript/editor.js) | Lexxy and ActionText, plus `tags-select` and `references-select`; loaded by the editor layout |

The bundles share [one Stimulus application](../../app/javascript/controllers/application.js). [`shared/_frontend_assets`](../../app/views/shared/_frontend_assets.html.erb) selects the bundles. [`esbuild.config.js`](../../esbuild.config.js) emits separate bundles for Propshaft to fingerprint.

Register controllers by hand in the narrowest entry point that reaches every view using them. Regenerating the Stimulus manifest can move reader/editor imports back into the core bundle, so review the diff if you use a generator.

## Lifecycle

Turbo navigation and frame replacement can disconnect and reconnect controllers. Prefer `data-action` for event bindings that Stimulus can manage. For manual listeners, retain the exact callback so `disconnect()` can remove it; close observers, clear timers, and cancel pending debounced work.

| Pattern | Example |
| --- | --- |
| Poll only while useful and remove document listeners on disconnect | [`pre_orders_state_component_controller.js`](../../app/javascript/controllers/pre_orders_state_component_controller.js) stops polling when the tab is hidden and cleans up its timer and listener. |
| Tear down an observer and guard duplicate requests | [`infinite_scroll_controller.js`](../../app/javascript/controllers/infinite_scroll_controller.js) disconnects its observer and checks both `loading` and `lastFetchedHref`. |
| Debounce high-frequency work | Reuse [`utils/debounce.js`](../../app/javascript/utils/debounce.js) and call its `.cancel()` handle in `disconnect()`, as the [article form](../../app/javascript/controllers/article_form_controller.js) does for autosave. |
| Reuse shared behavior | [`dropdown_controller.js`](../../app/javascript/controllers/dropdown_controller.js) uses `useTransition`; [`sidebar_controller.js`](../../app/javascript/controllers/sidebar_controller.js) uses `useHover`. |

## Change a controller

Use `<snake_case>_controller.js` and an identifier that matches its registration. Declare Stimulus `static values` and `static targets`, and guard optional targets with `has<Name>Target`. Match the view's `data-controller`, `data-action`, and target/value attributes when changing the interface.

Run `bun run lint-check` and `bun run test:js` for [`test/javascript/`](../../test/javascript/) coverage. For changes to registration or layout selection, run `bun run build` and verify the affected views across Turbo navigation. See [Local development](../how-to/local-development.md#verify-changes) for browser tests.
