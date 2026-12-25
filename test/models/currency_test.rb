# frozen_string_literal: true

# == Schema Information
#
# Table name: currencies
# Database name: primary
#
#  id         :bigint           not null, primary key
#  price_btc  :decimal(, )
#  price_usd  :decimal(, )
#  raw        :jsonb
#  symbol     :string
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  asset_id   :uuid
#  chain_id   :uuid
#
# Indexes
#
#  index_currencies_on_asset_id  (asset_id) UNIQUE
#

require "test_helper"

class CurrencyTest < ActiveSupport::TestCase
  setup do
    @btc = currencies(:btc)
  end

  test "exposes the well-known asset id constants" do
    assert_equal "c6d0c728-2624-429b-8e0d-d9d19b6592fa", Currency::BTC_ASSET_ID
  end

  test "btc returns the bitcoin currency" do
    assert_equal @btc, Currency.btc
  end

  test "btc returns nil when the bitcoin currency is absent" do
    @btc.destroy!

    assert_nil Currency.btc
  end

  test "pricable? returns true when the asset is in Article::SUPPORTED_ASSETS" do
    assert_predicate @btc, :pricable?
  end

  test "pricable? returns false for an unsupported asset" do
    @btc.asset_id = SecureRandom.uuid
    assert_not @btc.pricable?
  end

  test "pricable covers every supported asset" do
    # The article editor renders a selector over `Currency.pricable`, so an
    # asset missing from this scope is an asset no author can price in.
    assert_equal Article::SUPPORTED_ASSETS.sort, Currency.pricable.map(&:asset_id).sort
  end

  test "minimal_reward_amount returns the usd-derived amount when price_usd is positive" do
    # 0.5 USD at 50_000 USD/BTC = 0.00001 BTC, rounded up to 8 decimals
    assert_equal BigDecimal("0.00001"), @btc.minimal_reward_amount
  end

  test "minimal_reward_amount falls back to symbol defaults when price_usd is zero" do
    @btc.price_usd = 0
    assert_equal 0.00005, @btc.minimal_reward_amount
  end

  test "minimal_reward_amount derives from price_usd for a non-BTC asset" do
    # 0.5 USD at 1 USD/pUSD = 0.5 pUSD
    assert_equal BigDecimal("0.5"), currencies(:pusd).minimal_reward_amount
  end

  test "minimal_price_amount returns the usd-derived amount when price_usd is positive" do
    # 0.1 USD at 50_000 USD/BTC = 0.000002 BTC, rounded up to 8 decimals
    assert_equal BigDecimal("0.000002"), @btc.minimal_price_amount
  end

  test "minimal_price_amount honors the requested target price" do
    # 1.0 USD at 50_000 USD/BTC = 0.00002 BTC, rounded up to 8 decimals
    assert_equal BigDecimal("0.00002"), @btc.minimal_price_amount(1.0)
  end

  test "minimal_price_amount falls back to symbol defaults when price_usd is zero" do
    @btc.price_usd = 0
    assert_equal 0.00001, @btc.minimal_price_amount
  end

  test "minimal_price_amount derives from price_usd for a non-BTC asset" do
    # 0.1 USD at 2_000 USD/ETH = 0.00005 ETH, rounded up to 8 decimals
    assert_equal BigDecimal("0.00005"), currencies(:eth).minimal_price_amount
  end

  test "minimal_price_amount derives from price_usd for a stablecoin asset" do
    # 0.1 USD at 1 USD/pUSD = 0.1 pUSD
    assert_equal BigDecimal("0.1"), currencies(:pusd).minimal_price_amount
  end

  test "icon_url returns only absolute http(s) urls" do
    assert_equal "https://example.com/btc.png", @btc.icon_url

    @btc.raw = @btc.raw.merge("icon_url" => "icon_url")
    assert_nil @btc.icon_url

    @btc.raw = @btc.raw.except("icon_url")
    assert_nil @btc.icon_url
  end

  test "set_defaults caches Mixin Safe fetch_assets lookups" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache.lookup_store(:memory_store)
    Rails.cache.clear

    asset_id = SecureRandom.uuid
    calls = 0
    received_ids = nil
    payload = {
      "asset_id" => asset_id,
      "symbol" => "TST",
      "chain_id" => SecureRandom.uuid,
      "price_usd" => "1.0",
      "price_btc" => "0.00001"
    }

    with_quill_bot_stub do
      QuillBot.api.define_singleton_method(:fetch_assets) do |ids|
        calls += 1
        received_ids = ids
        { "data" => [ payload ] }
      end

      first = Currency.new(asset_id: asset_id)
      first.valid?
      second = Currency.new(asset_id: asset_id)
      second.valid?

      assert_equal 1, calls
      assert_equal [ asset_id ], received_ids
      assert_equal "TST", first.symbol
      assert_equal "TST", second.symbol
    end
  ensure
    Rails.cache = original_cache
  end

  test "set_defaults reads display fields from safe assets fetch" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache.lookup_store(:memory_store)
    Rails.cache.clear

    asset_id = SecureRandom.uuid
    payload = {
      "asset_id" => asset_id,
      "display_symbol" => "TST",
      "display_name" => "Test Token",
      "chain_id" => SecureRandom.uuid,
      "price_usd" => "1.0",
      "price_btc" => "0.00001"
    }

    with_quill_bot_stub do
      QuillBot.api.define_singleton_method(:fetch_assets) { |_ids| { "data" => [ payload ] } }

      currency = Currency.new(asset_id: asset_id)

      assert currency.valid?
      assert_equal "TST", currency.symbol
      assert_equal "Test Token", currency.name
    end
  ensure
    Rails.cache = original_cache
  end

  test "sync_prices! refreshes currencies in batches via fetch_assets" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache.lookup_store(:memory_store)
    Rails.cache.clear

    usdt = currencies(:usdt)
    with_quill_bot_stub do
      QuillBot.api.define_singleton_method(:fetch_assets) do |_ids|
        {
          "data" => [
            {
              "asset_id" => usdt.asset_id,
              "display_symbol" => "USDT",
              "display_name" => "Tether USD",
              "chain_id" => "43d61dcd-e413-450d-80b8-101d5e903357",
              "price_usd" => "1.001",
              "price_btc" => "0.000015"
            }
          ]
        }
      end

      updated = Currency.sync_prices!(asset_ids: [ usdt.asset_id ])
      assert_equal 1, updated
      usdt.reload
      assert_equal "USDT", usdt.symbol
      assert_equal "Tether USD", usdt.name
      assert_equal BigDecimal("1.001"), usdt.price_usd
      assert_equal BigDecimal("0.000015"), usdt.price_btc
    end
  ensure
    Rails.cache = original_cache
  end

  test "sync_prices! raises MixinBot::TransientError on nil or error envelopes" do
    usdt = currencies(:usdt)

    with_quill_bot_stub do
      [ nil, { "error" => { "code" => 500, "description" => "boom" } }, { "data" => nil } ].each do |bad_response|
        QuillBot.api.define_singleton_method(:fetch_assets) { |_ids| bad_response }

        assert_raises(MixinBot::TransientError) do
          Currency.sync_prices!(asset_ids: [ usdt.asset_id ])
        end
      end
    end
  end

  test "usdt and usdc are pricable with expected minimal amounts" do
    assert_predicate currencies(:usdt), :pricable?
    assert_predicate currencies(:usdc), :pricable?
    assert_not currencies(:pusd).pricable?
    assert_equal BigDecimal("0.5"), currencies(:usdt).minimal_reward_amount
    assert_equal BigDecimal("0.1"), currencies(:usdc).minimal_price_amount
  end

  test "set_defaults degrades to an empty asset when the Mixin client is unavailable" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache.lookup_store(:memory_store)
    Rails.cache.clear

    original_api = QuillBot.method(:api)
    QuillBot.define_singleton_method(:api) { raise QuillBot::ClientUnavailableError }

    currency = Currency.new(asset_id: SecureRandom.uuid)

    assert_nothing_raised { currency.valid? }
    assert_not currency.valid?
  ensure
    QuillBot.define_singleton_method(:api, original_api)
    Rails.cache = original_cache
  end
end
