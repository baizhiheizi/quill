# frozen_string_literal: true

# == Schema Information
#
# Table name: mixin_network_snapshots
# Database name: primary
#
#  id             :bigint           not null, primary key
#  amount         :decimal(, )
#  data           :string
#  processed_at   :datetime
#  transferred_at :datetime
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  asset_id       :uuid
#  opponent_id    :uuid
#  snapshot_id    :uuid
#  trace_id       :uuid
#  user_id        :uuid
#
# Indexes
#
#  index_mixin_network_snapshots_on_created_at    (created_at)
#  index_mixin_network_snapshots_on_processed_at  (processed_at)
#  index_mixin_network_snapshots_on_snapshot_id   (snapshot_id) UNIQUE
#  index_mixin_network_snapshots_on_trace_id      (trace_id)
#  index_mixin_network_snapshots_on_user_id       (user_id)
#

require "test_helper"

class MixinNetworkSnapshotTest < ActiveSupport::TestCase
  def build_snapshot(memo_payload:, amount: 1, asset_id: SecureRandom.uuid)
    MixinNetworkSnapshot.new(
      amount: amount,
      asset_id: asset_id,
      data: Base64.encode64(memo_payload.to_json),
      transferred_at: Time.current,
      user_id: SecureRandom.uuid,
      snapshot_id: SecureRandom.uuid,
      trace_id: SecureRandom.uuid
    )
  end

  test "legacy_4swap_snapshot? recognizes retired 4swap memo protocol" do
    trade = build_snapshot(memo_payload: { "s" => "4swapTrade", "t" => SecureRandom.uuid })
    refund = build_snapshot(memo_payload: { "s" => "4swapRefund", "t" => SecureRandom.uuid })
    payment = build_snapshot(memo_payload: { "t" => "BUY", "a" => SecureRandom.uuid })

    assert trade.legacy_4swap_snapshot?
    assert refund.legacy_4swap_snapshot?
    refute payment.legacy_4swap_snapshot?
  end

  test "process! does not silently create a payment for a legacy 4swap snapshot" do
    snapshot = build_snapshot(memo_payload: { "s" => "4swapTrade", "t" => SecureRandom.uuid })
    snapshot.save!

    assert_no_difference "Payment.count" do
      snapshot.process!
    end

    assert snapshot.reload.processed?
  end

  # The memo is arbitrary on-chain data: the `quill_payment?` gate checks key
  # presence, not that the cited uuid resolves. Before the `&.author` guard in
  # `Payment#setup_attributes`, this snapshot raised NoMethodError inside
  # `Payment.create!`, `process!` never reached `touch_proccessed_at`,
  # ProcessJob failed on every attempt, and MonitorJob died on the wedged
  # snapshot before reaching its admin alert.
  #
  # The surviving terminal state is pinned deliberately: the payment lands
  # paid with a nil payer, so no order can be placed (buyer must exist) and
  # no refund transfer is generated (the refund path returns early for a nil
  # payer). Whether such a payment should fall back to the sender is a
  # product decision — this test only records what actually happens.
  test "process! survives a CITE memo whose cite target does not resolve" do
    article = articles(:published_paid)
    snapshot = build_snapshot(
      memo_payload: { "t" => "CITE", "a" => article.uuid, "c" => SecureRandom.uuid },
      asset_id: article.asset_id
    )
    snapshot.save!

    stub_notifications! do
      with_quill_bot_stub do
        assert_nothing_raised { snapshot.process! }
      end
    end

    assert snapshot.reload.processed?, "an unresolvable cite target must not wedge the snapshot"
    payment = Payment.find_by(trace_id: snapshot.trace_id)
    assert payment.present?
    assert_nil payment.payer
    assert_equal "paid", payment.reload.state
    assert_nil payment.order, "a nil-payer CITE payment cannot place an order"
    assert_nil payment.refund_transfer, "a nil payer leaves nothing to refund"
  end

  test "decoded_memo reads the memo carried in data" do
    snapshot = build_snapshot(memo_payload: { "t" => "BUY", "a" => SecureRandom.uuid })

    assert_equal "BUY", snapshot.decoded_memo["t"]
    assert snapshot.payment_memo_correct?
  end

  test "decoded_memo fails open to an empty memo for a memo we did not write" do
    snapshot = build_snapshot(memo_payload: { "t" => "BUY", "a" => SecureRandom.uuid })
    snapshot.data = "REFUND"

    assert_equal({}, snapshot.decoded_memo)
    refute snapshot.payment_memo_correct?
    refute snapshot.legacy_4swap_snapshot?
  end

  test "poll_retry_delay increases with attempt count and caps at 60 seconds" do
    assert_in_delta 5.0, MixinNetworkSnapshot.poll_retry_delay(0), 0.001
    assert_in_delta 10.0, MixinNetworkSnapshot.poll_retry_delay(1), 0.001
    assert_in_delta 60.0, MixinNetworkSnapshot.poll_retry_delay(10), 0.001
  end

  test "poll_sleep_duration uses idle interval for partial pages" do
    assert_in_delta MixinNetworkSnapshot::POLLING_IDLE_INTERVAL,
                    MixinNetworkSnapshot.poll_sleep_duration(10),
                    0.001
  end

  test "poll_sleep_duration uses catch-up interval for full pages" do
    assert_in_delta MixinNetworkSnapshot::POLLING_INTERVAL,
                    MixinNetworkSnapshot.poll_sleep_duration(MixinNetworkSnapshot::POLLING_LIMIT),
                    0.001
  end

  test "poll_sleep_duration respects gate backoff remaining" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache.lookup_store(:memory_store)
    Rails.cache.clear
    original_jitter = Settings.mixin_api_gate.backoff.jitter_ratio
    Settings.mixin_api_gate.backoff.jitter_ratio = 0

    MixinApi::Gate.record_throttle(
      :quill_bot,
      MixinBot::RateLimitError.new(
        code: 429,
        description: "Too Many Requests",
        verb: "GET",
        path: "/safe/snapshots",
        retry_after: 12
      )
    )

    assert_operator MixinNetworkSnapshot.poll_sleep_duration(10), :>=, 11.0
  ensure
    Settings.mixin_api_gate.backoff.jitter_ratio = original_jitter
    Rails.cache = original_cache
  end

  test "removed dead scopes stay removed (processed + unprocessed remain)" do
    # Pin the third-round dead-scope sweep (PR #1896 cleanup).
    # `only_input` / `only_output` / `only_quill` were declared but unused
    # across app/, lib/, and test/. Seeing any of them re-added without an
    # accompanying caller is the regression this assertion catches.
    assert_includes MixinNetworkSnapshot.singleton_methods(false), :processed
    assert_includes MixinNetworkSnapshot.singleton_methods(false), :unprocessed

    refute_includes MixinNetworkSnapshot.singleton_methods(false), :only_input
    refute_includes MixinNetworkSnapshot.singleton_methods(false), :only_output
    refute_includes MixinNetworkSnapshot.singleton_methods(false), :only_quill
  end

  test "poll_once passes app_id instead of app and advances cursor past partial page" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache.lookup_store(:memory_store)
    Rails.cache.clear
    Rails.cache.write("last_polled_at", "2026-01-01T00:00:00.000000000Z")

    captured_kwargs = nil
    snapshot_id = SecureRandom.uuid
    snapshot_time = "2026-01-01T00:00:05.123456789Z"

    with_quill_bot_stub do
      QuillBot.api.define_singleton_method(:safe_snapshots) do |**kwargs|
        captured_kwargs = kwargs
        {
          "data" => [
            {
              "snapshot_id" => snapshot_id,
              "user_id" => SecureRandom.uuid,
              "opponent_id" => SecureRandom.uuid,
              "asset_id" => SecureRandom.uuid,
              "request_id" => SecureRandom.uuid,
              "amount" => "0.00000001",
              "memo" => "",
              "created_at" => snapshot_time
            }
          ]
        }
      end

      count = MixinNetworkSnapshot.poll_once
      assert_equal 1, count
      assert_equal QuillBot.api.client_id, captured_kwargs[:app_id]
      assert_not captured_kwargs.key?(:app)
      assert_equal "2026-01-01T00:00:05.123456790Z", Rails.cache.read("last_polled_at")

      # Re-polling the same boundary row must not duplicate the snapshot.
      assert_no_difference -> { MixinNetworkSnapshot.count } do
        MixinNetworkSnapshot.poll_once
      end
    end
  ensure
    Rails.cache = original_cache
  end

  test "poll_once raises InvalidPollResponseError on nil or error envelopes" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache.lookup_store(:memory_store)
    Rails.cache.clear
    Rails.cache.write("last_polled_at", "2026-01-01T00:00:00Z")

    with_quill_bot_stub do
      [ nil, { "error" => { "code" => 500, "description" => "boom" } }, { "data" => nil } ].each do |bad_response|
        QuillBot.api.define_singleton_method(:safe_snapshots) { |**_kwargs| bad_response }

        assert_raises(MixinNetworkSnapshot::InvalidPollResponseError) { MixinNetworkSnapshot.poll_once }
      end
    end
  ensure
    Rails.cache = original_cache
  end

  test "handle_poll_error escalates local retry delay without touching gate backoff for InvalidPollResponseError" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache.lookup_store(:memory_store)
    Rails.cache.clear
    MixinNetworkSnapshot.instance_variable_set(:@__retry, 0)

    slept = []
    original_sleep = MixinNetworkSnapshot.method(:sleep)
    MixinNetworkSnapshot.define_singleton_method(:sleep) { |duration| slept << duration }

    error = MixinNetworkSnapshot::InvalidPollResponseError.new("bad envelope")
    MixinNetworkSnapshot.handle_poll_error(error)
    MixinNetworkSnapshot.handle_poll_error(error)

    assert_equal [ 5.0, 10.0 ], slept
    assert_equal 0.0, MixinApi::Gate.backoff_remaining(:quill_bot)
  ensure
    MixinNetworkSnapshot.define_singleton_method(:sleep, original_sleep) if original_sleep
    MixinNetworkSnapshot.instance_variable_set(:@__retry, 0)
    Rails.cache = original_cache
  end

  test "next_poll_cursor uses inclusive boundary on full page and guards non-monotonic pages" do
    limit = MixinNetworkSnapshot::POLLING_LIMIT
    offset = "2026-01-01T00:00:01.000000000Z"

    full_page = Array.new(limit) do |i|
      { "created_at" => format("2026-01-01T00:00:%02d.000000000Z", 1 + (i / 10)) }
    end
    assert_equal full_page.last["created_at"], MixinNetworkSnapshot.next_poll_cursor(offset, full_page)

    same_ts_page = Array.new(limit) { { "created_at" => offset } }
    assert_nil MixinNetworkSnapshot.next_poll_cursor(offset, same_ts_page)

    descending_page = [
      { "created_at" => "2026-01-01T00:00:05.000000000Z" },
      { "created_at" => "2026-01-01T00:00:04.000000000Z" }
    ]
    assert_nil MixinNetworkSnapshot.next_poll_cursor(offset, descending_page)

    stale_page = [ { "created_at" => "2025-12-31T23:59:59.000000000Z" } ]
    assert_nil MixinNetworkSnapshot.next_poll_cursor(offset, stale_page)
  end
end
