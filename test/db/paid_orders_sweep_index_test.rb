# frozen_string_literal: true

require "test_helper"

# `Orders::BatchDistributeJob` — the every-10-minutes safety net that
# re-dispatches revenue distribution — runs `Order.paid.find_in_batches`,
# i.e. `WHERE orders.state = 'paid' ORDER BY orders.id LIMIT n` per batch.
# `orders.state` had no index, so every sweep seq-scanned the whole orders
# table (every purchase ever) to find the handful of rows still pending.
# The partial index keeps only paid rows and is keyed on `id` because
# `find_in_batches` pages by `id > cursor ORDER BY id`.
#
# The index is invisible to the models, so nothing fails when it goes away —
# the sweep just gets slower as the orders table grows. This test is the guard.
class PaidOrdersSweepIndexTest < ActiveSupport::TestCase
  test "orders carries the partial paid-state sweep index" do
    index = index_for(:orders, "index_orders_on_state_paid")

    assert_not_nil index, "orders lost its paid-orders sweep index"
    assert_equal %w[id], index.columns
    assert_match(/state.*=.*'paid'/, index.where.to_s)
  end

  private

  def index_for(table, name)
    ActiveRecord::Base.connection.indexes(table).find { |index| index.name == name }
  end
end
