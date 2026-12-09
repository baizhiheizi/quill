# Mixin API rate gate reference

The gate coordinates HTTP backoff for the Mixin SDK clients used by snapshot polling, settlement, and notifications. Reuse the wrapped clients so those callers share backoff for the same credential. OAuth exchanges and MixPay use separate clients.

## Clients and scopes

[`MixinApi.wrap`](../../app/libs/mixin_api/gate.rb) swaps `api.client` for a [`RateLimitedClient`](../../app/libs/mixin_api/rate_limited_client.rb) that wraps `get`, `post`, `fetch_get`, `fetch_post`, and `fetch_post_array`. All three client builders use background mode:

| Client builder | Scope | Default spacing |
| --- | --- | ---: |
| [`QuillBot.api`](../../app/libs/quill_bot.rb) | `quill_bot` | 500 ms |
| [`RevenueBot.api`](../../app/libs/revenue_bot.rb) | `revenue_bot` | 200 ms |
| [`MixinNetworkUser#mixin_api`](../../app/models/mixin_network_user.rb) | `user:<wallet UUID>` | 250 ms |

Defaults live under `mixin_api_gate` in [`config/settings.yml`](../../config/settings.yml). `user:*` shares a configuration entry but each wallet has its own state. An unknown scope falls back to 250 ms. `enabled: false` skips wrapping newly built clients.

## Backoff and retries

- Before a call, `Gate.acquire` waits out any cached backoff and spaces requests from the last recorded success for the scope. `Rails.cache` shares this state across processes in production. The mutex only serializes the waiting step inside one process; the HTTP calls themselves are not serialized. Development uses a null cache until you run `bin/rails dev:cache`, so spacing and backoff do not take effect there by default.
- On a `MixinBot::RateLimitError`, the gate uses a positive `retry_after` as the delay basis, otherwise exponential backoff. Jitter and the configured cool-down floor also apply. A successful call resets the attempt counter.
- Background mode retries throttles and errors classified by `MixinBot.retryable?` until 10 attempts or 120 seconds have elapsed, then re-raises the original error. These limits are checked between attempts, so they are thresholds, not deadlines that interrupt an in-flight call or wait. No client builder currently selects interactive mode.
- Permanent business errors pass through. The gate's warning lines carry scope and timing metadata; keep credentials, JWTs, PINs, and request bodies out of them.

## Caller behavior

[`MixinNetworkSnapshot.poll`](../../app/models/mixin_network_snapshot.rb) checks the Quill bot's backoff before polling and records failures that bubble up. [`Transfer.process_pending!`](../../app/models/transfer.rb) skips its sweep during the bot's backoff, and the transfer processor defers retryable errors via `retry_at`. Preserve these recovery paths so rate limits do not turn into permanent settlement failures.

Start with [`test/libs/mixin_api/gate_test.rb`](../../test/libs/mixin_api/gate_test.rb) and [`rate_limited_client_test.rb`](../../test/libs/mixin_api/rate_limited_client_test.rb) for retry and spacing behavior. See [Background jobs](background-jobs.md#retries) for the separate job-level retries.
