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

class MixinNetworkSnapshot < ApplicationRecord
  # Raised when `/safe/snapshots` returns HTTP 200/202 without a valid `data`
  # Array (or with an error envelope). Deliberately NOT a `MixinBot::TransientError`
  # because `RateLimitedClient` already called `Gate.release_success`, which
  # resets the shared gate's `:backoff_attempt` to 0; using local backoff in
  # `handle_poll_error` ensures retry delays escalate properly.
  class InvalidPollResponseError < StandardError; end

  # Catch-up pacing: at least one gate interval between full-page polls.
  POLLING_INTERVAL = 0.5
  # Idle pacing when caught up (partial page).
  POLLING_IDLE_INTERVAL = 5.0
  POLLING_LIMIT = 500
  POLL_RETRYABLE_ERRORS = [
    InvalidPollResponseError,
    MixinBot::RateLimitError,
    MixinBot::ResponseError,
    MixinBot::HttpError,
    MixinBot::RequestError,
    MixinBot::ServerError,
    MixinBot::TransientError,
    Faraday::TimeoutError,
    Faraday::ConnectionFailed,
    OpenSSL::SSL::SSLError
  ].freeze

  belongs_to :wallet, class_name: "MixinNetworkUser", foreign_key: :user_id, primary_key: :uuid, inverse_of: :snapshots, optional: true
  belongs_to :opponent, class_name: "User", primary_key: :mixin_uuid, optional: true
  belongs_to :opponent_wallet, class_name: "MixinNetworkUser", primary_key: :uuid, foreign_key: :opponent_id, inverse_of: false, optional: true
  belongs_to :currency, primary_key: :asset_id, foreign_key: :asset_id, inverse_of: :orders, optional: true

  validates :amount, presence: true
  validates :asset_id, presence: true
  validates :user_id, presence: true
  validates :snapshot_id, presence: true
  validates :trace_id, presence: true
  validates :transferred_at, presence: true

  after_commit :process_async, on: :create

  scope :processed, -> { where.not(processed_at: nil) }
  scope :unprocessed, -> { where(processed_at: nil) }

  def self.poll
    @__retry = 0

    loop do
      page_length = poll_once

      sleep poll_sleep_duration(page_length)

      @__retry = 0
    rescue *POLL_RETRYABLE_ERRORS => e
      handle_poll_error(e)
      retry
    rescue ActiveRecord::StatementInvalid => e
      logger.error e.inspect
      ActiveRecord::Base.connection.reconnect!

      retry
    rescue StandardError => e
      handle_poll_error(e, notify: true)
      retry
    end
  end

  def self.poll_once
    wait_for_gate_backoff!

    offset = last_polled_at

    r = QuillBot.api.safe_snapshots(offset:, limit: POLLING_LIMIT, order: "ASC", app_id: QuillBot.api.client_id)
    unless r.respond_to?(:[]) && r["error"].blank? && r["data"].is_a?(Array)
      logger.warn "MixinNetworkSnapshot.poll received invalid response for offset=#{offset}: #{r.inspect}"
      raise InvalidPollResponseError, r.inspect
    end

    snapshots = r["data"]
    logger.info "polled #{snapshots.length} mixin SAFE snapshots, since #{offset}"

    snapshots.each do |snapshot|
      next if snapshot["user_id"].blank? || snapshot["snapshot_id"].blank?

      # Mixin hands the memo back hex-encoded; unpacking it here restores the
      # memo as we wrote it (a base64 string), which `Mixin::Memo.decode`
      # reads back on the instances.
      data =
        begin
          [ snapshot["memo"] ].pack("H*")
        rescue StandardError => e
          logger.error e.inspect
          nil
        end

      begin
        create_with(
          asset_id: snapshot["asset_id"],
          amount: snapshot["amount"],
          data:,
          transferred_at: snapshot["created_at"],
          user_id: snapshot["user_id"],
          opponent_id: snapshot["opponent_id"],
          snapshot_id: snapshot["snapshot_id"],
          trace_id: snapshot["request_id"]
        ).find_or_create_by!(
          snapshot_id: snapshot["snapshot_id"]
        )
      rescue ActiveRecord::RecordNotUnique
        next
      end
    end

    next_cursor = next_poll_cursor(offset, snapshots)
    Rails.cache.write("last_polled_at", next_cursor) if next_cursor.present?

    snapshots.length
  end

  def self.next_poll_cursor(offset, snapshots)
    return nil if snapshots.empty?

    offset_time = parse_snapshot_time(offset)
    timestamps = snapshots.filter_map { |s| parse_snapshot_time(s["created_at"]) }
    return nil if timestamps.empty? || timestamps.length != snapshots.length

    monotonic = timestamps.each_cons(2).all? { |a, b| a <= b }
    if !monotonic || (offset_time.present? && timestamps.first < offset_time)
      logger.warn "MixinNetworkSnapshot.poll ignoring non-monotonic snapshot page (offset=#{offset}, first=#{snapshots.first['created_at']}, last=#{snapshots.last['created_at']})"
      return nil
    end

    last_created_at = snapshots.last["created_at"]
    last_time = timestamps.last

    if snapshots.length < POLLING_LIMIT
      (last_time + Rational(1, 1_000_000_000)).utc.rfc3339(9)
    elsif offset_time.nil? || last_time > offset_time
      last_created_at
    else
      logger.warn "MixinNetworkSnapshot.poll full page shares identical timestamp #{last_created_at}; cursor not advanced"
      nil
    end
  end

  def self.parse_snapshot_time(value)
    return nil if value.blank?

    Time.rfc3339(value.to_s).utc
  rescue ArgumentError
    nil
  end

  def self.wait_for_gate_backoff!
    remaining = MixinApi::Gate.backoff_remaining(:quill_bot)
    sleep remaining if remaining.positive?
  end

  def self.poll_sleep_duration(page_length)
    base = page_length < POLLING_LIMIT ? POLLING_IDLE_INTERVAL : POLLING_INTERVAL
    [ base, MixinApi::Gate.backoff_remaining(:quill_bot) ].max
  end

  def self.handle_poll_error(error, notify: false)
    logger.error error.inspect
    MixinApi::ErrorNotification.notify_unless_mixin_api(error, context: "MixinNetworkSnapshot.poll") if notify && Rails.env.production?

    delay =
      if error.is_a?(MixinBot::RateLimitError)
        MixinApi::Gate.record_throttle(:quill_bot, error)
      elsif MixinBot.retryable?(error)
        MixinApi::Gate.record_retryable(:quill_bot, error)
      else
        poll_retry_delay(@__retry)
      end

    sleep delay if delay.positive?
    @__retry += 1
  end

  def self.poll_retry_delay(attempt)
    base = POLLING_IDLE_INTERVAL
    [ base * (2**[ attempt, 6 ].min), 60 ].min
  end

  def self.last_polled_at
    Rails.cache.fetch("last_polled_at", expires_in: 5.minutes, race_condition_ttl: 10.seconds) do
      MixinNetworkSnapshot.order(transferred_at: :desc).first&.transferred_at&.utc&.rfc3339(9) || Time.current.utc.rfc3339(9)
    end
  end

  def decoded_memo
    @decoded_memo ||= Mixin::Memo.decode(data)
  end

  def payment_memo_correct?
    Mixin::Memo.quill_payment?(decoded_memo)
  end

  def processed?
    processed_at?
  end

  def process!
    return if processed?

    if legacy_4swap_snapshot?
      notify_legacy_4swap_snapshot
    elsif amount.positive?
      process_payment_snapshot
    end

    touch_proccessed_at
  end

  # The 4swap/Pando Lake cross-asset payment path has been retired, but a
  # snapshot using its memo protocol could still arrive if a trade was
  # in-flight at deploy time. Surface it loudly instead of silently marking
  # it processed with no follow-up action.
  def legacy_4swap_snapshot?
    decoded_memo["s"].in? %w[4swapTrade 4swapRefund]
  end

  def notify_legacy_4swap_snapshot
    error = StandardError.new("Received legacy 4swap snapshot after removal of the swap payment path")
    Rails.logger.error "#{error.message}: snapshot_id=#{snapshot_id}, trace_id=#{trace_id}"
    ExceptionNotifier.notify_exception(error, data: { snapshot_id:, trace_id:, memo: decoded_memo }) if Rails.env.production?
  end

  def process_payment_snapshot
    return if amount.negative?
    # not valid payment
    return unless payment_memo_correct?

    Currency.find_or_create_by(asset_id:)
    Payment
      .create_with(
        raw: {
          amount:,
          memo: data,
          asset_id:,
          opponent_id:,
          snapshot_id:,
          trace_id:
        }
      ).find_or_create_by!(trace_id:)
  end

  def touch_proccessed_at
    update processed_at: Time.current
  end

  def process_async
    MixinNetworkSnapshots::ProcessJob.perform_later id
  end

  def price_tag
    [ format("%.8f", amount), currency.symbol ].join(" ")
  end

  def snapshot_url
    format("https://mixin.one/%<snapshot_id>s", snapshot_id:)
  end
end
