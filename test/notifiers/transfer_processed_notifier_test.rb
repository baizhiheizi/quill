# frozen_string_literal: true

require "test_helper"

class TransferProcessedNotifierTest < ActiveSupport::TestCase
  setup do
    @recipient = users(:author)
    ensure_notification_setting!(@recipient)
    @transfer = create_transfer!(recipient: @recipient)
  end

  test "message joins the received translation, price tag, and transfer type" do
    deliver_notifier!(TransferProcessedNotifier, record: @transfer, transfer: @transfer, recipient: @recipient)

    notification = notification_for(@recipient)

    assert_includes notification.message,
                    I18n.t("notifiers.transfer_processed_notifier.notification.received")
    assert_includes notification.message, @transfer.price_tag
    assert_includes notification.message,
                    I18n.t("notifiers.transfer_processed_notifier.notification.author_revenue")
  end

  test "transfer_type label switches to reader_revenue for reader_revenue transfers" do
    @transfer.update! transfer_type: :reader_revenue

    deliver_notifier!(TransferProcessedNotifier, record: @transfer, transfer: @transfer, recipient: @recipient)

    notification = notification_for(@recipient)

    assert_includes notification.message,
                    I18n.t("notifiers.transfer_processed_notifier.notification.reader_revenue")
    assert_not_includes notification.message,
                        I18n.t("notifiers.transfer_processed_notifier.notification.author_revenue")
  end

  test "transfer_type label switches to payment_refund for refund transfers" do
    @transfer.update! transfer_type: :payment_refund

    deliver_notifier!(TransferProcessedNotifier, record: @transfer, transfer: @transfer, recipient: @recipient)

    assert_includes notification_for(@recipient).message,
                    I18n.t("notifiers.transfer_processed_notifier.notification.payment_refund")
  end

  test "url anchors to the mixin snapshot" do
    deliver_notifier!(TransferProcessedNotifier, record: @transfer, transfer: @transfer, recipient: @recipient)

    notification = notification_for(@recipient)

    assert_includes notification.url, "https://mixin.one/snapshots/"
    assert_includes notification.url, @transfer.snapshot_id
  end

  test "data payload uses V1 APP_CARD format with explicit shareable false and snapshot action" do
    with_quill_bot_stub do
      deliver_notifier!(TransferProcessedNotifier, record: @transfer, transfer: @transfer, recipient: @recipient)

      notification = notification_for(@recipient)
      payload = notification.data

      assert_equal QuillBotStub::FAKE_CLIENT_ID, payload[:app_id]
      assert_equal @transfer.price_tag.truncate(36), payload[:title]
      assert_equal notification.message.truncate(1024), payload[:description]
      assert_equal false, payload[:shareable]
      assert_not payload.key?(:action), "V1 APP_CARD must omit legacy top-level action key"
      assert_equal 1, payload[:actions].size
      assert_equal "mixin://snapshots?trace=#{@transfer.trace_id}", payload[:actions].first[:action]
      assert_equal I18n.t("notifiers.transfer_processed_notifier.notification.view_snapshot"), payload[:actions].first[:label]
      assert payload[:actions].first[:color].present?
    end
  end

  test "a platform-bot Safe transfer (wallet nil) is delivered to web and messenger" do
    @transfer.update! wallet: nil

    deliver_notifier!(TransferProcessedNotifier, record: @transfer, transfer: @transfer, recipient: @recipient)

    notification = notification_for(@recipient)
    assert notification.may_notify_via_mixin_bot?
    assert notification.may_notify_via_web?
    assert notification.web_visible?
  end
end
