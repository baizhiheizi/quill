# frozen_string_literal: true

require "test_helper"

# Tests guard behavior for `SessionsController#twitter`, including blank cache
# keys that previously raised 500.
class SessionsControllerTest < ActionController::TestCase
  tests SessionsController

  setup do
    @previous_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end

  teardown do
    Rails.cache = @previous_cache
  end

  test "twitter redirects to root when the state param is absent" do
    get :twitter

    assert_redirected_to root_path
  end

  test "twitter redirects to root for a state that has no cached auth" do
    get :twitter, params: { state: "unknown-state" }

    assert_redirected_to root_path
  end

  test "twitter redirects to root when the cached auth names no user" do
    Rails.cache.write "orphan-state", { code_verifier: "verifier", uid: "no-such-uid" }

    get :twitter, params: { state: "orphan-state" }

    assert_redirected_to root_path
  end
end
