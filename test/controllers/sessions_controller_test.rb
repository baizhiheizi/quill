# frozen_string_literal: true

require "test_helper"

# Tests auth, state/nonce binding, replay protection, and error guards for
# `SessionsController#twitter_auth` and `SessionsController#twitter`.
class SessionsControllerTest < ActionController::TestCase
  tests SessionsController

  setup do
    @previous_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    @user = users(:author)
  end

  teardown do
    Rails.cache = @previous_cache
  end

  test "twitter_auth redirects unauthenticated requests instead of raising 500" do
    get :twitter_auth

    assert_redirected_to root_path
  end

  test "twitter redirects unauthenticated requests" do
    get :twitter, params: { state: "some-state", code: "some-code" }

    assert_redirected_to root_path
  end

  test "twitter redirects to root when state or code param is absent" do
    sign_in_as(@user)

    get :twitter
    assert_redirected_to root_path

    get :twitter, params: { state: "valid-state" }
    assert_redirected_to root_path
  end

  test "twitter redirects to root for a state that has no cached auth" do
    sign_in_as(@user)

    get :twitter, params: { state: "unknown-state", code: "oauth-code" }

    assert_redirected_to root_path
  end

  test "twitter rejects non-hash and un-namespaced cache entries" do
    sign_in_as(@user)
    Rails.cache.write("last_polled_at", "2026-01-01T00:00:00Z")
    Rails.cache.write("twitter_oauth:state:bad-state", "not-a-hash")

    get :twitter, params: { state: "last_polled_at", code: "oauth-code" }
    assert_redirected_to root_path

    get :twitter, params: { state: "bad-state", code: "oauth-code" }
    assert_redirected_to root_path
  end

  test "twitter rejects mismatched uid or missing/mismatched session nonce" do
    sign_in_as(@user)
    nonce = SecureRandom.hex(32)
    session[:twitter_oauth_nonce] = nonce
    Rails.cache.write(
      "twitter_oauth:state:wrong-user",
      { code_verifier: "v", uid: users(:reader_one).uid, nonce: nonce },
      expires_in: 10.minutes
    )

    get :twitter, params: { state: "wrong-user", code: "oauth-code" }
    assert_redirected_to root_path

    session[:twitter_oauth_nonce] = "different-nonce"
    Rails.cache.write(
      "twitter_oauth:state:wrong-nonce",
      { code_verifier: "v", uid: @user.uid, nonce: nonce },
      expires_in: 10.minutes
    )

    get :twitter, params: { state: "wrong-nonce", code: "oauth-code" }
    assert_redirected_to root_path
  end

  test "twitter consumes state on first use and prevents replay" do
    sign_in_as(@user)
    nonce = SecureRandom.hex(32)
    state = "replay-state"
    session[:twitter_oauth_nonce] = nonce
    Rails.cache.write(
      "twitter_oauth:state:#{state}",
      { code_verifier: "verifier", uid: @user.uid, nonce: nonce },
      expires_in: 10.minutes
    )

    fake_token = Object.new
    fake_token.define_singleton_method(:access_token) { "tok" }
    fake_token.define_singleton_method(:get) do |_url|
      Struct.new(:body).new({ "data" => { "id" => "tw-1", "username" => "author_tw" } }.to_json)
    end

    fake_client = Object.new
    fake_client.define_singleton_method(:code_verifier=) { |_v| }
    fake_client.define_singleton_method(:authorization_code=) { |_c| }
    fake_client.define_singleton_method(:access_token!) { fake_token }

    original = TwitterBot.method(:oauth_client)
    TwitterBot.define_singleton_method(:oauth_client) { fake_client }

    get :twitter, params: { state: state, code: "oauth-code" }
    assert_redirected_to dashboard_account_path
    assert_nil Rails.cache.read("twitter_oauth:state:#{state}")
    assert_equal "tw-1", @user.reload.twitter_authorization&.uid

    # Replay with the same state fails because state and nonce were consumed.
    get :twitter, params: { state: state, code: "oauth-code" }
    assert_redirected_to root_path
  ensure
    TwitterBot.define_singleton_method(:oauth_client, original) if original
  end

  test "twitter redirects to root when users/me returns non-JSON" do
    sign_in_as(@user)
    state = "non-json-state"
    prime_valid_twitter_oauth_state(@user, state)

    stub_twitter_oauth_client(fake_twitter_access_token(body: "<html>Bad Gateway</html>")) do
      assert_no_difference "UserAuthorization.count" do
        get :twitter, params: { state: state, code: "oauth-code" }
      end
    end

    assert_redirected_to root_path
  end

  test "twitter redirects to root when users/me request fails" do
    sign_in_as(@user)

    [
      HTTPClient::TimeoutError.new("execution expired"),
      HTTPClient::BadResponseError.new("bad gateway")
    ].each_with_index do |error, index|
      state = "failed-users-me-#{index}"
      prime_valid_twitter_oauth_state(@user, state)

      stub_twitter_oauth_client(fake_twitter_access_token(error: error)) do
        get :twitter, params: { state: state, code: "oauth-code" }
      end

      assert_redirected_to root_path
    end
  end

  private

  def sign_in_as(user)
    user_session = user.sessions.create!(info: { ip: "127.0.0.1", user_agent: "Rails Testing" })
    session[:current_session_id] = user_session.uuid
  end

  def prime_valid_twitter_oauth_state(user, state)
    nonce = SecureRandom.hex(32)
    session[:twitter_oauth_nonce] = nonce
    Rails.cache.write(
      "twitter_oauth:state:#{state}",
      { code_verifier: "verifier", uid: user.uid, nonce: nonce },
      expires_in: 10.minutes
    )
  end

  def fake_twitter_access_token(body: nil, error: nil)
    token = Object.new
    token.define_singleton_method(:access_token) { "tok" }
    token.define_singleton_method(:get) do |_url|
      raise error if error

      Struct.new(:body).new(body)
    end
    token
  end

  def stub_twitter_oauth_client(access_token)
    original = TwitterBot.method(:oauth_client)
    client = Object.new
    client.define_singleton_method(:code_verifier=) { |_v| }
    client.define_singleton_method(:authorization_code=) { |_c| }
    client.define_singleton_method(:access_token!) { access_token }
    TwitterBot.define_singleton_method(:oauth_client) { client }

    yield
  ensure
    TwitterBot.define_singleton_method(:oauth_client, original) if original
  end
end
