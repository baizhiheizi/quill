# frozen_string_literal: true

require "test_helper"

class QuillBotTest < ActiveSupport::TestCase
  setup do
    @original_api = QuillBot.method(:api)
    @original_signing_api = QuillBot.method(:signing_api)
    @original_build_api = QuillBot.method(:build_api)
    @original_build_signing_api = QuillBot.method(:build_signing_api)
    @original_credentials = Rails.application.credentials
    QuillBot.reset_clients!
  end

  teardown do
    QuillBot.define_singleton_method(:api, @original_api)
    QuillBot.define_singleton_method(:signing_api, @original_signing_api)
    QuillBot.define_singleton_method(:build_api, @original_build_api)
    QuillBot.define_singleton_method(:build_signing_api, @original_build_signing_api)
    QuillBot.private_class_method(:build_api, :build_signing_api)
    QuillBot.reset_clients!
  end

  test "api raises ClientUnavailableError when the client fails to build" do
    QuillBot.define_singleton_method(:build_api) { raise StandardError, "boom" }

    error = assert_raises(QuillBot::ClientUnavailableError) { QuillBot.api }
    assert_equal "boom", error.message
  end

  test "signing_api raises ClientUnavailableError when the client fails to build" do
    QuillBot.define_singleton_method(:build_signing_api) { raise StandardError, "sign-boom" }

    error = assert_raises(QuillBot::ClientUnavailableError) { QuillBot.signing_api }
    assert_equal "sign-boom", error.message
  end

  test "api strips signing keys while signing_api preserves spend_key in an isolated client" do
    session_seed = "11" * 32
    spend_seed = "22" * 32
    fake_creds = {
      quill_bot: {
        app_id: SecureRandom.uuid,
        session_id: SecureRandom.uuid,
        session_private_key: session_seed,
        server_public_key: "33" * 32,
        spend_private_key: spend_seed,
        pin: spend_seed
      }
    }

    original_method = Rails.application.credentials.method(:[])
    Rails.application.credentials.define_singleton_method(:[]) { |key| fake_creds[key] }

    session_client = QuillBot.api
    signing_client = QuillBot.signing_api

    assert_not_same session_client, signing_client
    assert_nil session_client.config.spend_key
    assert_nil session_client.config.pin
    assert_not_nil signing_client.config.spend_key
    assert_not_nil signing_client.config.pin
  ensure
    Rails.application.credentials.define_singleton_method(:[], original_method) if original_method
  end
end
