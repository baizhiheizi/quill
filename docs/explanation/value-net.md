# The value net

Quill rewards people who paid for an article before later readers arrived. The default article split is **10% platform, 40% earlier readers, 50% author**. The item stores its ratios, and the author's actual payout is the remainder after fees and other payouts. With no earlier readers, their share stays with the author.

## How the split works

[`Orders::Distributable`](../../app/models/concerns/orders/distributable.rb) selects buy and tip orders (`buy_article` and `reward_article`) for the same article with both an earlier `id` and an earlier `created_at`. Citation orders do not add weight. Buy and tip amounts for the same reader are combined by Mixin UUID. Shares are proportional to the earlier orders' `total` if their asset matches the current order; otherwise the service weights them by `value_btc`.

For example, three readers each pay 100 sats in order. With the default ratios and no reference or collection shares:

| Payment | Platform | Author | Earlier readers |
| --- | ---: | ---: | --- |
| A pays 100 | 10 | 90 | None |
| B pays 100 | 10 | 50 | A gets 40 |
| C pays 100 | 10 | 50 | A and B get 20 each |

The author receives 190 sats, the platform keeps 30, and the readers receive 80 altogether.

### References, collections, and rounding

- Each cited article's author earns its configured reference ratio of the payment total.
- A configured collection share is divided equally among buyers of the parent collection. A purchase **of the collection itself** pays the platform and collection author; it does not reward earlier buyers.
- Payouts are floored to eight decimal places. Reader and reference shares below `0.00000001` are skipped; the per-buyer collection share must be strictly greater than that minimum. Remaining amounts go into the author remainder; an article author payout below the minimum is skipped.
- Transfers use `payment.asset_id`, even when BTC values determine the weights. MixPay pre-orders settle in the item's asset; an incoming payment in a different asset is refunded instead of creating an order.

## Settlement targets

| Payout | Mixin recipient |
| --- | --- |
| Platform (`quill_revenue`) | `QuillBot.api.client_id` |
| Author | Item author's `mixin_uuid` |
| Early reader | Earlier order buyer's `mixin_uuid` |
| Reference | Cited article author's `mixin_uuid` |
| Collection share | Collection order buyer's `mixin_uuid` |

Every revenue transfer debits `payment.wallet_id`. If the platform bot received the payment, it retains its fee and no transfer to itself is created. [`Order#all_transfers_generated?`](../../app/models/order.rb) checks the sum of transfers from the funding wallet against the order total, minus the platform's retained share when applicable. Completion means transfer records exist; processing them is separate.

No application code provisions Mixin wallets. `User#wallet_id` and `Article#wallet_id` only read existing wallet rows, and existing rows remain available to admin tooling. Keep it that way: provisioning a Mixin Network user is a billed action, so it must be an explicit decision rather than a side effect of a lookup.

## Distribution and retries

[`Orders::DistributeJob`](../../app/jobs/orders/distribute_job.rb) resolves the order by `trace_id` and calls [`Orders::DistributeService`](../../app/services/orders/distribute_service.rb). The service locks the order row, skips completed orders, and uses deterministic transfer trace IDs to make retries safe. [`Orders::BatchDistributeJob`](../../app/jobs/orders/batch_distribute_job.rb) re-enqueues paid orders on its [recurring schedule](../../config/recurring.yml).

When changing settlement, start with the [distribution service tests](../../test/services/orders/) and [`test/models/order_test.rb`](../../test/models/order_test.rb).
