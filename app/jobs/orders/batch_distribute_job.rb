# frozen_string_literal: true

class Orders::BatchDistributeJob < ApplicationJob
  queue_as :low

  BATCH_SIZE = 100

  def perform
    # Iterate in bounded batches so a re-scan under the blanket ApplicationJob
    # retry never re-enqueues the whole backlog in one shot. Isolate per-order
    # enqueue failures so one bad record can't abort the sweep for every other
    # paid order; each order still dispatches its own Orders::DistributeJob,
    # which is row-locked via DistributeService.
    #
    # The batches run with inlined literals (unprepared_statement). Rails
    # prepares named statements by default, and a named statement falls back
    # to a generic, parameter-blind plan after five executions on a pooled
    # connection — Solid Queue's worker connections live forever, so this
    # every-10-minute sweep spends its life in that generic plan. A generic
    # plan cannot prove `state = $1` implies the partial index's
    # `WHERE state = 'paid'` predicate, so it walks orders_pkey instead and
    # index_orders_on_state_paid never engages (bin/measure-paid-sweep-indexes
    # shows the fallback). Literal text is planned fresh on every run and
    # keeps the index. Only this query changes shape: the enqueue below runs
    # on the queue database's own connection.
    Order.connection.unprepared_statement do
      Order.paid.find_in_batches(batch_size: BATCH_SIZE) do |orders|
        orders.each do |order|
          order.distribute_async
        rescue => e
          Rails.logger.error "Orders::BatchDistributeJob enqueue failed for order #{order.id}: #{e.class} #{e.message}"
          Rails.error.report(e, handled: true, severity: :warning,
                             context: { job: self.class.name, order_id: order.id })
        end
      end
    end
  end
end
