# Benchmarks

Lightweight, stdlib-only timing harness for known hot paths. Uses test fixtures so results are reproducible on any machine with a prepared test database.

## Run

```bash
bin/benchmark                    # all scenarios
bin/benchmark article_search     # name substring filter
```

Optional env vars:

| Variable | Default | Purpose |
|----------|---------|---------|
| `BENCHMARK_WARMUP` | 2 | Discarded iterations before measuring |
| `BENCHMARK_ITERATIONS` | 5 | Measured iterations (mean/min/max reported) |

Example:

```bash
BENCHMARK_ITERATIONS=10 bin/benchmark article_search.bought
```

## Scenarios

| Name | Hot path |
|------|----------|
| `article_search.popularity` | Default feed (`order_by_popularity`) |
| `article_search.bought` | Purchased-articles filter |
| `article_search.subscribed` | Subscribed-authors filter |
| `article.random_readers` | SQL-sampled reader avatars |
| `home.active_authors` | Signed-out home active-authors sample (`ORDER BY RANDOM() LIMIT 5`) |
| `home.active_authors.legacy` | Pre-optimisation shape (`LIMIT 20` + Ruby `sample(5)`) for A/B comparison |
| `dashboard.orders.eager_load` | `Dashboard::OrdersController#index` includes shape (citer + buyer avatar chain) |
| `dashboard.orders.legacy` | Pre-optimisation shape (no includes) for A/B comparison |
| `admin.mixin_network_snapshots.eager_load` | `Admin::MixinNetworkSnapshotsController#index` includes shape (wallet + opponent_wallet + currency + opponent avatar chain) |
| `admin.mixin_network_snapshots.legacy` | Pre-optimisation shape (no includes) for A/B comparison |

## Limitations

- Fixture data is small; absolute milliseconds are **not** production representative.
- Use for **relative** before/after comparisons on the same machine (e.g. after a query optimization).
- Not run in CI by default. A future optional smoke job with `benchmark-ips` and thresholds is out of scope for v1.

## Paid-orders sweep index

```bash
bin/measure-paid-sweep-indexes
ORDERS=160000 PAID=24 bin/measure-paid-sweep-indexes
```

The script forces the Rails test environment, temporarily replaces data with
synthetic rows inside a rolled-back transaction, and compares PostgreSQL plans
with and without the partial index. Run it against an isolated test database:
the truncation and index changes take locks until rollback. It also compares
the literal batch queries against prepared statements after six executions.

## Adding scenarios

1. Register in `hot_paths.rb` with `Benchmarks::Runner.register("name") { ... }`.
2. Optional one-time setup: `Benchmarks::Runner.setup("name") { ... }` (must match a registered name).
