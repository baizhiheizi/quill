# frozen_string_literal: true

require "test_helper"

class UsersControllerTest < IntegrationTestCase
  test "show renders the public profile" do
    user = users(:author)

    get user_path(user)

    assert_response :success
    assert_match user.name, response.body
  end

  # FR-008 / SC-007: the public profile must never surface earnings or
  # on-chain financial figures, only modest public stats (post count,
  # subscriber count, join date).
  test "show never renders earnings or revenue figures" do
    user = users(:author)

    get user_path(user)

    assert_response :success
    assert_no_match(/revenue|earning/i, response.body)
  end

  test "show records an impression for a browser and skips crawlers" do
    user = users(:author)

    assert_no_difference -> { Impression.where(impressionable: user).count } do
      get user_path(user),
          headers: { "User-Agent" => "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)" }
    end

    assert_difference -> { Impression.where(impressionable: user).count }, 1 do
      get user_path(user),
          headers: { "User-Agent" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/120.0.0.0 Safari/537.36" }
    end

    assert_response :success
  end
end
