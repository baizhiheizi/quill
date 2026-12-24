# frozen_string_literal: true

# `MixinApi.wrap` is defined in gate.rb, which Zeitwerk loads only when
# `MixinApi::Gate` is referenced. Name it here: this module wraps every API it
# builds, and the poller process (bin/mixin_blaze) never touches the gate.
require_dependency "mixin_api/gate"

module QuillBot
  SIGNING_CREDENTIAL_KEYS = %i[spend_key spend_private_key pin].freeze

  # Raised when the Mixin API client fails to build. Callers get a typed error
  # instead of a nil client, so the failure surfaces at its source.
  class ClientUnavailableError < StandardError; end

  # Session-only client for web/OAuth/read/messaging paths. Signing keys
  # (`spend_key`, `spend_private_key`, `pin`) are stripped before construction.
  def self.api
    @api ||= wrap_api(build_api, mode: :background)
  rescue StandardError => e
    Rails.logger.error e
    raise ClientUnavailableError, e.message
  end

  # Isolated signing client for payout execution only.
  def self.signing_api
    @signing_api ||= wrap_api(build_signing_api, mode: :background)
  rescue StandardError => e
    Rails.logger.error e
    raise ClientUnavailableError, e.message
  end

  def self.reset_clients!
    @api = nil
    @signing_api = nil
  end

  def self.build_api
    MixinBot::API.new(**session_credentials, debug: Rails.env.development?)
  end

  def self.build_signing_api
    MixinBot::API.new(**signing_credentials, debug: Rails.env.development?)
  end

  def self.raw_credentials
    (Rails.application.credentials[:quill_bot] || {}).symbolize_keys
  end

  def self.session_credentials
    raw_credentials.except(*SIGNING_CREDENTIAL_KEYS)
  end

  def self.signing_credentials
    creds = raw_credentials
    if creds[:spend_key].blank? && creds[:spend_private_key].present?
      creds[:spend_key] = creds.delete(:spend_private_key)
    end
    creds.delete(:spend_private_key)
    creds
  end

  def self.wrap_api(api, mode:)
    MixinApi.wrap(api, scope: :quill_bot, mode: mode)
  end
  private_class_method :build_api, :build_signing_api, :raw_credentials,
                       :session_credentials, :signing_credentials, :wrap_api

  def self.generate_app_report
    <<~TEXT
      ## Quill Report #{Time.current.to_date}

      ### Last 24 Hours
      - New Users: #{User.where(created_at: 24.hours.ago...).count}
      - Articles: #{Article.where(published_at: 24.hours.ago...).count}
      - Orders: #{Order.completed.where(created_at: 24.hours.ago...).count}
      - Volume: $#{Order.completed.where(updated_at: 24.hours.ago...).sum(:value_usd).round(4)}

      ### Last 7 days
      - New Users: #{User.where(created_at: 7.days.ago...).count}
      - Articles: #{Article.where(published_at: 7.days.ago...).count}
      - Orders: #{Order.completed.where(created_at: 7.days.ago...).count}
      - Volume: $#{Order.completed.where(updated_at: 7.days.ago...).sum(:value_usd).round(4)}

      ### Last 30 days
      - New Users: #{User.where(created_at: 30.days.ago...).count}
      - Articles: #{Article.where(published_at: 30.days.ago...).count}
      - Orders: #{Order.completed.where(created_at: 30.days.ago...).count}
      - Volume: $#{Order.completed.where(updated_at: 30.days.ago...).sum(:value_usd).round(4)}

      ### Total
      - Users: #{User.count}
      - Articles: #{Article.only_published.count}
      - Orders: #{Order.completed.count}
      - Volume: $#{Order.completed.sum(:value_usd).round(4)}
    TEXT
  end
end
