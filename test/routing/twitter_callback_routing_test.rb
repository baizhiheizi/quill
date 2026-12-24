# frozen_string_literal: true

require "test_helper"

# Verifies Twitter's callback is matched before the omniauth catch-all
# `match "/auth/:provider/callback"` in `config/routes.rb`, while other
# providers (e.g. Mixin) continue routing to `Oauth::CallbacksController#create`.
class TwitterCallbackRoutingTest < ActionController::TestCase
  test "twitter callback routes to sessions#twitter before omniauth catch-all" do
    assert_recognizes(
      { controller: "sessions", action: "twitter" },
      "/auth/twitter/callback"
    )
  end

  test "mixin callback still routes to oauth/callbacks#create" do
    assert_recognizes(
      { controller: "oauth/callbacks", action: "create", provider: "mixin" },
      "/auth/mixin/callback"
    )
  end
end
