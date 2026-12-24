# frozen_string_literal: true

# == Schema Information
#
# Table name: payments
# Database name: primary
#
#  id          :bigint           not null, primary key
#  amount      :decimal(, )
#  memo        :string
#  raw         :json
#  state       :string
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  asset_id    :uuid
#  opponent_id :uuid
#  payer_id    :uuid
#  snapshot_id :uuid
#  trace_id    :uuid
#
# Indexes
#
#  index_payments_on_asset_id     (asset_id)
#  index_payments_on_opponent_id  (opponent_id)
#  index_payments_on_payer_id     (payer_id)
#  index_payments_on_trace_id     (trace_id) UNIQUE
#
require "test_helper"

class PaymentTest < ActiveSupport::TestCase
  setup do
    @article = articles(:published_paid)
    @payer = users(:reader_one)
  end

  test "memo_correct? validates BUY memos" do
    memo = build_payment_memo(type: "BUY", article: @article)
    payment = Payment.new(memo: memo)

    assert payment.memo_correct?
  end

  test "decoded_memo parses base64 payload" do
    memo = build_payment_memo(type: "REWARD", article: @article)
    payment = Payment.new(memo: memo)

    assert_equal "REWARD", payment.decoded_memo["t"]
    assert_equal @article.uuid, payment.decoded_memo["a"]
  end

  test "decoded_memo reads both wire encodings still present in persisted rows" do
    payload = { "t" => "BUY", "a" => @article.uuid }.to_json

    assert_equal "BUY", Payment.new(memo: Base64.urlsafe_encode64(payload, padding: false)).decoded_memo["t"]
    assert_equal "BUY", Payment.new(memo: Base64.encode64(payload)).decoded_memo["t"]
  end

  test "decoded_memo fails open to an empty memo for a payload we did not write" do
    payment = Payment.new(memo: "not-valid-base64-memo")

    assert_equal({}, payment.decoded_memo)
    refute payment.memo_correct?
  end

  test "BUY payment creates buy_article order" do
    with_quill_bot_stub do
      payment = create_payment!(payer: @payer, article: @article, order_type: "BUY", amount: @article.price)

      assert payment.completed?
      assert_equal "buy_article", payment.order.order_type
      assert_equal @payer, payment.order.buyer
    end
  end

  test "REWARD payment creates reward_article order" do
    with_quill_bot_stub do
      payment = create_payment!(payer: @payer, article: @article, order_type: "REWARD", amount: 0.5)

      assert payment.completed?
      assert_equal "reward_article", payment.order.order_type
    end
  end

  test "REVENUE payment completes without order" do
    with_quill_bot_stub do
      payment = create_payment!(payer: @payer, article: @article, order_type: "REVENUE", amount: 0.01)

      assert payment.completed?
      assert_nil payment.order
    end
  end

  test "memo_correct? rejects memos without article or collection id" do
    payload = Base64.encode64({ "t" => "BUY" }.to_json)
    payment = Payment.new(memo: payload)

    refute payment.memo_correct?
  end

  test "memo_correct? rejects unknown transaction types" do
    memo = build_payment_memo(type: "SWAP", article: @article)
    payment = Payment.new(memo: memo)

    refute payment.memo_correct?
  end

  test "CITE payment creates cite_article order with citer" do
    citer = articles(:high_revenue)

    with_quill_bot_stub do
      memo = build_payment_memo(type: "CITE", article: @article, citer: citer)
      payment = create_payment_from_memo!(
        memo: memo,
        payer: citer.author,
        amount: @article.price,
        asset_id: @article.asset_id
      )

      assert payment.completed?
      assert_equal "cite_article", payment.order.order_type
      assert_equal citer, payment.order.citer
      assert_equal citer.author, payment.payer
    end
  end

  test "collection BUY payment creates buy_collection order" do
    collection = Collection.create!(
      uuid: SecureRandom.uuid,
      name: "Payment Test Collection",
      symbol: "PTC",
      description: "Collection for payment tests",
      author: users(:author),
      asset_id: Currency::BTC_ASSET_ID,
      price: 0.001,
      revenue_ratio: 0.1,
      state: "listed"
    )

    with_quill_bot_stub do
      payment = create_payment!(
        payer: @payer,
        collection: collection,
        order_type: "BUY",
        amount: collection.price
      )

      assert payment.completed?
      assert_equal "buy_collection", payment.order.order_type
      assert_equal collection, payment.order.item
    end
  end

  test "blocked buyer payment triggers refund instead of order" do
    @article.author.block_user(@payer)

    with_quill_bot_stub do
      payment = create_payment!(payer: @payer, article: @article, order_type: "BUY", amount: @article.price)

      assert_nil payment.order
      assert payment.refund_transfer.present?
    end
  end

  test "asset mismatch on article payment triggers refund instead of stalling" do
    with_quill_bot_stub do
      memo = build_payment_memo(type: "BUY", article: @article)
      payment = create_payment_from_memo!(
        memo: memo,
        payer: @payer,
        amount: @article.price,
        asset_id: SecureRandom.uuid
      )

      assert_nil payment.order
      assert payment.refund_transfer.present?
      assert payment.paid?
    end
  end

  test "asset mismatch on collection payment triggers refund instead of stalling" do
    collection = Collection.create!(
      uuid: SecureRandom.uuid,
      name: "Payment Mismatch Collection",
      symbol: "PMC",
      description: "Collection for asset mismatch payment test",
      author: users(:author),
      asset_id: Currency::BTC_ASSET_ID,
      price: 0.001,
      revenue_ratio: 0.1,
      state: "listed"
    )
    memo = build_payment_memo(type: "BUY", collection: collection)

    with_quill_bot_stub do
      payment = create_payment_from_memo!(
        memo: memo,
        payer: @payer,
        amount: collection.price,
        asset_id: SecureRandom.uuid
      )

      assert_nil payment.order
      assert payment.refund_transfer.present?
      assert payment.paid?
    end
  end

  test "refund transfer memo is REFUND, not REDUND (fixes typo on on-chain label)" do
    @article.author.block_user(@payer)

    with_quill_bot_stub do
      payment = create_payment!(payer: @payer, article: @article, order_type: "BUY", amount: @article.price)

      assert_nil payment.order
      assert_equal "REFUND", payment.refund_transfer.memo
    end
  end

  test "invalid memo does not create order" do
    with_quill_bot_stub do
      payment = nil
      stub_notifications! do
        payment = Payment.create!(
          amount: @article.price,
          raw: {
            "amount" => @article.price.to_s,
            "asset_id" => @article.asset_id,
            "memo" => "not-valid-base64-memo",
            "opponent_id" => @payer.mixin_uuid,
            "snapshot_id" => SecureRandom.uuid,
            "trace_id" => SecureRandom.uuid
          },
          asset_id: @article.asset_id,
          snapshot_id: SecureRandom.uuid,
          trace_id: SecureRandom.uuid,
          payer: @payer
        )
      end

      assert_nil payment.order
    end
  end

  # === Memo-item priming (`Payment.prime_memo_items!`) ===

  test "prime_memo_items! answers #article from the batch with the author preloaded" do
    payment = Payment.new(memo: build_payment_memo(type: "BUY", article: @article))

    queries = capture_sql { Payment.prime_memo_items!([ payment ]) }

    assert_equal 1, queries.count { |q| q.include?('FROM "articles"') }
    assert_equal @article.id, payment.article.id
    assert payment.article.association(:author).loaded?,
           "Expected the primed article's author to be preloaded"
  end

  test "prime_memo_items! answers #collection from the batch" do
    collection = Collection.create!(
      uuid: SecureRandom.uuid,
      name: "Prime Collection",
      symbol: "PRC",
      description: "A collection for the priming test",
      author: @payer,
      asset_id: @article.asset_id,
      price: 0.001,
      revenue_ratio: 0.1,
      state: "listed"
    )
    payment = Payment.new(memo: build_payment_memo(type: "BUY", collection: collection))

    queries = capture_sql { Payment.prime_memo_items!([ payment ]) }

    assert_equal 1, queries.count { |q| q.include?('FROM "collections"') }
    assert_equal collection.id, payment.collection.id
  end

  test "a primed miss answers nil without a live fallback query" do
    payment = Payment.new(memo: build_payment_memo(type: "BUY", article: @article))
    Payment.prime_memo_items!([ payment ])
    payment.prime_memo_items!({}, {})

    queries = capture_sql { assert_nil payment.article }

    assert_empty queries.grep(/FROM "articles"/)
  end

  test "an unprimed payment keeps the live per-row lookup" do
    payment = Payment.new(memo: build_payment_memo(type: "BUY", article: @article))

    queries = capture_sql { assert_equal @article.id, payment.article.id }

    assert_equal 1, queries.count { |q| q.include?('FROM "articles"') }
  end

  test "setup_attributes preserves exact 8-decimal amounts without float conversion" do
    %w[0.00000001 0.12345678 1.00000009].each do |amount_str|
      payment = Payment.new(
        raw: {
          "amount" => amount_str,
          "asset_id" => @article.asset_id,
          "memo" => "invalid",
          "opponent_id" => @payer.mixin_uuid,
          "snapshot_id" => SecureRandom.uuid,
          "trace_id" => SecureRandom.uuid
        }
      )
      payment.valid?

      assert_instance_of BigDecimal, payment.amount
      assert_equal BigDecimal(amount_str), payment.amount
      assert_equal amount_str, payment.amount.to_s("F")
    end
  end
end
