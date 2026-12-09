# Background jobs reference

[`app/jobs/`](../../app/jobs/) holds ActiveJob classes. [`bin/jobs`](../../bin/jobs) runs Solid Queue in development and production, using the `queue` SQLite database. Rails tests use the test adapter.

## Queues

Set the job's queue with `queue_as`. [`config/queue.yml`](../../config/queue.yml) maps queues to workers: production isolates `critical` from `default` and `low`, while development uses one worker group for all three. [`config/recurring.yml`](../../config/recurring.yml) holds schedules and any per-schedule queue overrides for development and production.

Mission Control is mounted at `/admin/jobs`. The `AdminConstraint` on the mount makes the path return `404` without an administrator session, and that constraint is the only protection: `config/initializers/mission_control.rb` sets `base_controller_class` and `http_basic_auth_enabled` on `config.mission_control.jobs`, but the engine copies those values during `before_initialize`, before initializers load, so neither applies. The controllers therefore inherit `ApplicationController` instead of `Admin::BaseController`, and the engine's HTTP Basic auth stays on. It prompts for the `mission_control.http_basic_auth_user` and `mission_control.http_basic_auth_password` credentials when they are set, and returns `401` when they are not.

## Where to look

| Workflow | Jobs and entry points |
| --- | --- |
| Publish or edit an article | [`Articles::NotifyForFirstPublishedJob`, `DetectLocaleJob`, `GeneratePosterJob`](../../app/jobs/articles/): first-publish notifications and locale detection use `default`; on-demand posters use `low`. |
| Subscriber notifications | [`Collections::NotifySubscribersJob`](../../app/jobs/collections/notify_subscribers_job.rb) for collection listing; [`Comments::NotifySubscribersJob`](../../app/jobs/comments/notify_subscribers_job.rb) for new comments. Both use `default`. |
| Distribute a paid order | [`Orders::DistributeJob`](../../app/jobs/orders/distribute_job.rb) looks up the order by `trace_id` on `critical`; [`BatchDistributeJob`](../../app/jobs/orders/batch_distribute_job.rb) rescans paid orders every ten minutes on `low`. [`Orders::NotifyJob` and `UpdateCacheJob`](../../app/jobs/orders/) handle purchase notifications and article revenue totals. |
| Ingest or recover Mixin snapshots | [`bin/mixin_blaze`](../../bin/mixin_blaze) polls Mixin Safe. [`MixinNetworkSnapshots::ProcessJob`](../../app/jobs/mixin_network_snapshots/process_job.rb) processes stored snapshots on `critical`; [`MonitorJob`](../../app/jobs/mixin_network_snapshots/monitor_job.rb) retries delayed rows and alerts on `low`. |
| Send a transfer | [`Transfers::ProcessJob`](../../app/jobs/transfers/process_job.rb) runs on creation, one at a time per `trace_id`; [`ProcessPendingJob`](../../app/jobs/transfers/process_pending_job.rb) sweeps eligible unprocessed transfers every minute. Both use `critical`. [`MonitorJob`](../../app/jobs/transfers/monitor_job.rb) retries and alerts on unprocessed rows older than 12 hours on `low`. |
| Deliver Mixin messages or prepare accounts | [`MixinMessages::SendJob`](../../app/jobs/mixin_messages/send_job.rb), [`Users::PrepareJob`](../../app/jobs/users/prepare_job.rb), and [`MixinNetworkUsers` jobs](../../app/jobs/mixin_network_users/) use `default`. |
| Refresh statistics | [`DailyStatistics::GenerateJob`](../../app/jobs/daily_statistics/generate_job.rb) rolls up yesterday's data; [`Transfers::CacheStatsJob`](../../app/jobs/transfers/cache_stats_job.rb) refreshes cached transfer totals. Both use `low`. |

## Retries

[`ApplicationJob`](../../app/jobs/application_job.rb) retries known transient failures (including rate limits and deadlocks) and reports discards for missing records and permanent Mixin errors. The [Mixin API rate gate](mixin-api-gate.md) can also retry within a request. Preserve idempotency across both layers; see [Value net → Distribution and retries](../explanation/value-net.md#distribution-and-retries) for order settlement.

## Stale transfers

Use the **Stale** filter in `/admin/transfers` for parked transfers. In [`Admin::TransfersController`](../../app/controllers/admin/transfers_controller.rb):

- `POST /admin/transfers/:transfer_id/stale` parks an unprocessed transfer. `Transfer#stale!` sets `stale_at` and `staled_by_id`, clears `retry_at`, and emits no notification.
- `POST /admin/transfers/:transfer_id/reactivate` clears the stale markers and makes it eligible for the next pending sweep. Processed transfers cannot be parked or reactivated.

The pending and monitor sweeps use `Transfer.unprocessed`, which excludes stale rows. This is a sweep filter, not a cancellation of any job already enqueued for the transfer.

## Add a job

Inherit from `ApplicationJob`, choose a queue, and enqueue async work with `perform_later`. Use an after-commit path when the job depends on a record being committed, and make it safe to retry. Register recurring work in `config/recurring.yml`. Put tests in [`test/jobs/`](../../test/jobs/) alongside the matching namespace.
