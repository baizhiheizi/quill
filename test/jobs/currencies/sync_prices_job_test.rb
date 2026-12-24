# frozen_string_literal: true

require "test_helper"

class Currencies::SyncPricesJobTest < ActiveSupport::TestCase
  test "enqueues on low queue and calls Currency.sync_prices!" do
    assert_equal "low", Currencies::SyncPricesJob.new.queue_name

    called = false
    original = Currency.method(:sync_prices!)
    Currency.define_singleton_method(:sync_prices!) { called = true }

    Currencies::SyncPricesJob.perform_now

    assert called
  ensure
    Currency.define_singleton_method(:sync_prices!, original)
  end
end
