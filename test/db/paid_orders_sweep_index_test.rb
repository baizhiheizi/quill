# frozen_string_literal: true

require "test_helper"

# `Orders::BatchDistributeJob` — the every-10-minutes safety net that
# re-dispatches revenue distribution — runs `Order.paid.find_in_batches`,
# i.e. `WHERE orders.state = 'paid' ORDER BY orders.id LIMIT n` per batch.
# `orders.state` had no index, so every sweep seq-scanned the whole orders
# table (every purchase ever) to find the handful of rows still pending.
#
# The index is invisible to the models, so nothing fails when it goes away —
# the sweep just gets slower as the orders table grows. This test is the
# guard: it asserts the property the sweep needs (some index that can serve
# `WHERE state = 'paid' AND id > cursor ORDER BY id LIMIT n`) rather than one
# exact shape — the shipped partial index on `(id)` and a `(state, id)` index
# both qualify.
class PaidOrdersSweepIndexTest < ActiveSupport::TestCase
  test "orders carries an index that can serve the paid-orders sweep" do
    serving = Order.with_connection do |connection|
      connection.indexes(:orders).any? { |index| serves_paid_sweep?(index) }
    end

    assert serving,
           "no index on orders can serve the paid-orders sweep " \
           "(WHERE state = 'paid' AND id > cursor ORDER BY id LIMIT n)"
  end

  private

  # The shipped shape: keyed on `id` with a `state = 'paid'` predicate, so
  # the sweep is an ordered index scan and the index only ever holds paid
  # rows. The predicate has to be provable from the query's `state = 'paid'`
  # qual, which is why the job sweeps under unprepared_statement (a
  # parameter-blind generic plan cannot prove it).
  def partial_paid_index?(index)
    predicate = index.where.to_s.delete('()"').gsub("::text", "")
    Array(index.columns).first == "id" && predicate == "state = 'paid'"
  end

  # An equally acceptable alternative: equality on the leading `state`
  # followed by `id` serves the cursor paging with the id order already
  # satisfied inside the fixed state.
  def state_id_index?(index)
    index.where.nil? && Array(index.columns).first(2) == %w[state id]
  end

  def serves_paid_sweep?(index)
    index.valid? && index.using == :btree && (partial_paid_index?(index) || state_id_index?(index))
  end
end
