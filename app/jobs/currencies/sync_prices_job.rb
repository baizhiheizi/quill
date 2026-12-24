# frozen_string_literal: true

module Currencies
  class SyncPricesJob < ApplicationJob
    queue_as :low

    def perform
      Currency.sync_prices!
    end
  end
end
