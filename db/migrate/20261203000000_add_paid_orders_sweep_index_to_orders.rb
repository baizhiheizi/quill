# frozen_string_literal: true

# `Orders::BatchDistributeJob` — the recurring safety net that re-dispatches
# revenue distribution for any purchase whose `after_create_commit` enqueue
# was missed — runs `Order.paid.find_in_batches` every 10 minutes, forever.
# `orders.state` was never indexed, so each sweep seq-scanned the whole
# orders table (every purchase ever) to find the handful of rows still in
# `paid`; the cost grows linearly with lifetime sales and renews every
# 10 minutes.
#
# The index is partial (`WHERE (state = 'paid')`) because completed and
# stale orders permanently leave the sweep's working set: only paid rows
# are ever in it, so the index stays tiny regardless of how large the
# orders table grows, and it is keyed on `id` because `find_in_batches`
# pages `WHERE state = 'paid' AND id > ? ORDER BY id LIMIT ?` — a pure
# ordered index scan, no sort.
class AddPaidOrdersSweepIndexToOrders < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    # If a concurrent build is interrupted, check pg_index.indisvalid. Drop
    # any invalid index with DROP INDEX CONCURRENTLY outside a transaction
    # before retrying db:migrate; IF NOT EXISTS would silently leave it invalid.
    add_index :orders, :id, name: "index_orders_on_state_paid", where: "state = 'paid'", algorithm: :concurrently
    # Same reasoning as AddMissingFeedIndexes: a fresh index on a populated
    # table has no statistics, so the planner would keep the seq scan until
    # the next autovacuum. Analyze now so the sweep is index-backed from the
    # first run after migrating.
    execute "ANALYZE orders"
  end

  def down
    remove_index :orders, name: "index_orders_on_state_paid", algorithm: :concurrently
    execute "ANALYZE orders"
  end
end
