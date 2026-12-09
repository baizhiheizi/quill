# Mixin API rate gate reference

> **30-second summary:** All outbound Mixin API calls pass through `MixinApi::Gate` via `MixinApi::RateLimitedClient`, wrapped by `MixinApi.wrap` at exactly three sites (QuillBot, RevenueBot, per-user clients). The gate spaces requests per credential scope (500ms/200ms/250ms minimum intervals), honors `Retry-After` on 429s with jittered exponential backoff and a cool-down, retries transient failures in background mode (max 10 attempts / 120s), and re-raises throttling to interactive callers after 5s. Configuration lives in `config/settings.yml` → `mixin_api_gate`; shared state lives in `Rails.cache` so Puma, Solid Queue workers, and `mixin_blaze` coordinate.

## Why this exists

Snapshot polling, transfer settlement, and bot notifications all call the Mixin API concurrently. Without coordination they collectively trip Mixin's rate limits, and a single 429 must never mark a money-moving transfer permanently failed. The gate is the one place that knows about throttling; callers keep their existing rescue contracts for business errors.

## Components

| Piece | Path | Role |
|-------|------|------|
| `MixinApi::Gate` | `app/libs/mixin_api/gate.rb` | Per-scope spacing (mutex + `Rails.cache`), throttle/retryable bookkeeping, backoff calculation, `throttled?` / `backoff_remaining` queries for callers |
| `MixinApi::RateLimitedClient` | `app/libs/mixin_api/rate_limited_client.rb` | Delegating client wrapping `get`, `post`, `fetch_get`, `fetch_post`, `fetch_post_array` in the acquire → call → success/throttle cycle |
| `MixinApi.wrap(api, scope:, mode:)` | `app/libs/mixin_api/gate.rb` | Factory: swaps `api.client` for a `RateLimitedClient`; returns `api` unchanged when the gate is disabled or `api` is blank |

## Scopes and wrap sites

Scope is the credential identity, gated independently so one scope's backoff never blocks another. Only three sites wrap clients; everything else goes through those singletons/methods:

| Site | Scope | Mode |
|------|-------|------|
| `QuillBot.api` (`app/libs/quill_bot.rb`) | `:quill_bot` | `:background` |
| `RevenueBot.api` (`app/libs/revenue_bot.rb`) | `:revenue_bot` | `:background` |
| `MixinNetworkUser#mixin_api` (`app/models/mixin_network_user.rb`) | `"user:#{mixin_uuid}"` | `:background` |

Blaze WebSocket connections are out of scope — the gate covers HTTP API calls only.

## Behavior

- **Proactive spacing:** before each call, `Gate.acquire` waits out any active backoff for the scope, then enforces the scope's `min_interval_ms` since the last successful request.
- **Throttle (429):** `RateLimitError` is recorded with `record_throttle` — honors the error's `retry_after` when present, otherwise exponential backoff from `Settings.mixin_api_gate.backoff` (1s initial, ×2 multiplier, 60s max), with jitter (±25%) and a 300s cool-down floor after 5 consecutive attempts. State is shared via `Rails.cache` (`mixin_api_gate:<scope>:*`, TTL = max backoff/cool-down + 60s) behind a per-scope mutex.
- **Background mode:** retries throttled *and* retryable (`MixinBot.retryable?`) errors until 10 attempts or 120s elapse, then re-raises the original error.
- **Interactive mode:** waits up to `interactive_max_wait_seconds` (5s), then re-raises the `RateLimitError` unchanged — used by synchronous paths such as OAuth login, whose controller rescues it.
- **Non-throttle errors** in interactive mode, and non-retryable errors in background mode, pass through on the first call untouched. Business errors (`NotFoundError`, `InsufficientBalanceError`, …) are never converted or swallowed.
- **Caller side:** `MixinNetworkSnapshot.poll`, `Transfer#process_pending!` / `#check!`, etc. query `Gate.throttled?` / `backoff_remaining` and record throttles defensively even though the gate normally absorbs them.

Invariants: never log credentials, JWTs, PINs, or request bodies; one warn line (`[MixinApi::Gate] scope=… throttle …` / `retryable …`) per recorded event; `record_throttle` raises `ArgumentError` unless the error responds to `throttle?`.

## Configuration

`config/settings.yml` → `mixin_api_gate`:

```yaml
mixin_api_gate:
  enabled: true
  interactive_max_wait_seconds: 5
  background_max_attempts: 10
  background_max_wait_seconds: 120
  scopes:
    quill_bot:
      min_interval_ms: 500
    revenue_bot:
      min_interval_ms: 200
    user:
      min_interval_ms: 250
  backoff:
    initial_seconds: 1
    max_seconds: 60
    multiplier: 2
    jitter_ratio: 0.25
    cool_down_after_attempts: 5
    cool_down_seconds: 300
```

Missing scope config falls back to the `user` scope defaults (250ms). Setting `enabled: false` makes `MixinApi.wrap` return the API unchanged.

## Tests

`test/libs/mixin_api/gate_test.rb` and `test/libs/mixin_api/rate_limited_client_test.rb` cover spacing, `retry_after` handling, exponential backoff growth/cap, interactive re-raise, background retry-then-succeed, pass-through of non-throttle errors, and the disabled-gate no-op wrap.

## See also

- [Background jobs](./background-jobs.md) — the polling/settlement jobs that run behind the gate
- [Explanation → Architecture](../explanation/architecture.md) — where Mixin integrations sit in the system
