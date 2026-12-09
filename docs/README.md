# Quill documentation

Start with [AGENTS.md](../AGENTS.md) for repo conventions and quick checks, or pick the page closest to your task.

## How-to guides

- [Local development](how-to/local-development.md): prepare the databases, run the app, and verify changes.
- [Deploy with Kamal](how-to/deploy-with-kamal.md): release, inspect running roles, and roll back.

## Reference

- [HTTP API](reference/api.md): access tokens, article endpoints, response fields, and errors.
- [Services](reference/services.md): article discovery, rendering, tags, OAuth, and distribution entry points.
- [Background jobs](reference/background-jobs.md): queues, schedules, retries, and stale transfers.
- [Notifiers](reference/notifiers.md): event kinds, audiences, and web and Mixin delivery.
- [Design system](reference/design-system.md): tokens, view primitives, and lint rules.
- [Stimulus controllers](reference/stimulus-controllers.md): controller registration, bundle boundaries, and lifecycle.
- [Mixin API rate gate](reference/mixin-api-gate.md): credential scopes, backoff, and caller behavior.

## Explanation

- [Architecture](explanation/architecture.md): routes, app surfaces, and shared infrastructure.
- [Content storage](explanation/content-storage.md): ActionText, legacy Markdown, snapshots, and media.
- [Value net](explanation/value-net.md): early-reader rewards, payout math, and settlement.

Pages follow the Diátaxis types by folder: `how-to/` for tasks, `reference/` for lookup, and `explanation/` for background.

## Maintain these docs

- Update the page that owns a contract in the same change as the code. Link to that page from related pages instead of restating it.
- Ground descriptions in the linked implementation, configuration, and tests. Prefer links over copied settings, inventories, and snippets, which drift.
- Keep commands runnable from the repository root. State the environment and prerequisites where they matter, and use placeholders for credentials.
- Open each page with a short summary, then the detail. Use GitHub-flavored Markdown, plain English, active voice, and the present tense. Address the reader as "you" in how-to steps.
- Keep repo-wide guidance in [AGENTS.md](../AGENTS.md). Put task-specific detail here, and add new pages to the index above.

Documentation gaps are tracked as issues with the `documentation` label. Open a draft pull request for review. Human onboarding lives in [CONTRIBUTING.md](../CONTRIBUTING.md); the [README](../README.md) is the product overview.
