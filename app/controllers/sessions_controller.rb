# frozen_string_literal: true

class SessionsController < ApplicationController
  TWITTER_OAUTH_STATE_PREFIX = "twitter_oauth:state:"
  TWITTER_OAUTH_STATE_TTL = 10.minutes

  before_action :authenticate_user!, only: %i[twitter_auth twitter]

  def new
    if from_mixin_messenger?
      @return_to = params[:return_to]
      render :mixin_auth, layout: "application"
    end
  end

  def twitter_auth
    client = TwitterBot.oauth_client
    return redirect_to dashboard_account_path if client.blank?

    auth_uri =
      client
      .authorization_uri(
        scope: %i[
          users.read
          tweet.read
          offline.access
        ]
      )
    nonce = SecureRandom.hex(32)
    session[:twitter_oauth_nonce] = nonce
    Rails.cache.write(
      twitter_oauth_cache_key(client.state),
      { code_verifier: client.code_verifier, uid: current_user.uid, nonce: nonce },
      expires_in: TWITTER_OAUTH_STATE_TTL
    )
    redirect_to auth_uri, allow_other_host: true
  end

  def twitter
    return redirect_to root_path if params[:state].blank? || params[:code].blank?

    cache_key = twitter_oauth_cache_key(params[:state])
    auth = Rails.cache.read(cache_key)
    Rails.cache.delete(cache_key)
    expected_nonce = session.delete(:twitter_oauth_nonce)
    return redirect_to root_path unless valid_twitter_oauth_state?(auth, expected_nonce)

    client = TwitterBot.oauth_client
    return redirect_to root_path if client.blank?

    client.code_verifier = auth[:code_verifier]
    client.authorization_code = params[:code]
    access_token = client.access_token!
    res = JSON.parse access_token.get("https://api.twitter.com/2/users/me?user.fields=profile_image_url").body
    return redirect_to root_path unless res.is_a?(Hash) && res["data"].is_a?(Hash)

    raw = res["data"].merge(access_token: access_token.access_token)

    if current_user.twitter_authorization.present?
      current_user.twitter_authorization.update(
        raw:,
        uid: raw["id"]
      )
    else
      current_user.user_authorizations.create(
        provider: :twitter,
        raw:,
        uid: raw["id"]
      )
    end
    redirect_to dashboard_account_path
  rescue Rack::OAuth2::Client::Error,
         JSON::ParserError,
         OAuth2::Error,
         Faraday::TimeoutError,
         Faraday::ConnectionFailed,
         HTTPClient::TimeoutError,
         HTTPClient::BadResponseError
    redirect_to root_path
  end

  def delete
    user_sign_out
    session[:posthog_reset] = true

    redirect_to root_path
  end

  private

  def twitter_oauth_cache_key(state)
    "#{TWITTER_OAUTH_STATE_PREFIX}#{state}"
  end

  def valid_twitter_oauth_state?(auth, expected_nonce)
    return false unless auth.is_a?(Hash)
    return false if expected_nonce.blank? || !auth[:nonce].is_a?(String)
    return false unless ActiveSupport::SecurityUtils.secure_compare(expected_nonce.to_s, auth[:nonce])
    return false unless auth[:uid] == current_user.uid

    auth[:code_verifier].present?
  end

  def request_info
    {
      ip: request.ip,
      user_agent: request.user_agent
    }
  end
end
