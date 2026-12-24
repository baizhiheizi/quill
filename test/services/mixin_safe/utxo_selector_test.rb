# frozen_string_literal: true

require "test_helper"

class MixinSafe::UtxoSelectorTest < ActiveSupport::TestCase
  def fake_api_with_pages(pages)
    api = Object.new
    calls = []
    api.define_singleton_method(:calls) { calls }
    api.define_singleton_method(:safe_outputs) do |**kwargs|
      calls << kwargs
      { "data" => pages.shift || [] }
    end
    api
  end

  test "skips outputs carrying inscription_hash and selects smallest fungible outputs first" do
    api = fake_api_with_pages([
      [
        { "output_id" => "insc", "amount" => "10.0", "inscription_hash" => "abc123", "sequence" => 1 },
        { "output_id" => "med", "amount" => "0.5", "sequence" => 2 },
        { "output_id" => "tiny", "amount" => "0.1", "sequence" => 3 },
        { "output_id" => "small", "amount" => "0.2", "sequence" => 4 }
      ]
    ])

    utxos = MixinSafe::UtxoSelector.call(api:, asset_id: Currency::BTC_ASSET_ID, amount: "0.25")

    assert_equal %w[tiny small], utxos.map { |u| u["output_id"] }
  end

  test "raises MixinBot::UtxoInsufficientError when only inscription outputs exist" do
    api = fake_api_with_pages([
      [
        { "output_id" => "insc", "amount" => "10.0", "inscription_hash" => "deadbeef", "sequence" => 1 }
      ]
    ])

    assert_raises(MixinBot::UtxoInsufficientError) do
      MixinSafe::UtxoSelector.call(api:, asset_id: Currency::BTC_ASSET_ID, amount: "1.0")
    end
  end

  test "falls back to largest-first when 256 smallest UTXOs do not cover target" do
    dust = Array.new(260) { |i| { "output_id" => "dust-#{i}", "amount" => "0.0001", "sequence" => i + 1 } }
    large = { "output_id" => "large", "amount" => "1.0", "sequence" => 300 }
    api = fake_api_with_pages([ dust + [ large ] ])

    utxos = MixinSafe::UtxoSelector.call(api:, asset_id: Currency::BTC_ASSET_ID, amount: "0.5")

    assert_equal [ "large" ], utxos.map { |u| u["output_id"] }
  end

  test "paginates across multiple pages using sequence offset" do
    page1 = Array.new(MixinSafe::UtxoSelector::PAGE_LIMIT) do |i|
      { "output_id" => "p1-#{i}", "amount" => "0.0001", "sequence" => i + 1 }
    end
    page2 = [ { "output_id" => "p2-big", "amount" => "5.0", "sequence" => 501 } ]
    api = fake_api_with_pages([ page1, page2 ])

    utxos = MixinSafe::UtxoSelector.call(api:, asset_id: Currency::BTC_ASSET_ID, amount: "1.0")

    assert_equal 2, api.calls.size
    assert_equal 500, api.calls.last[:offset]
    assert_equal [ "p2-big" ], utxos.map { |u| u["output_id"] }
  end
end
