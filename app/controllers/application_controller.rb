# frozen_string_literal: true

class ApplicationController < ActionController::Base
  include Pagy::Method
  include Localizable
  include ViewerActionSets
  include Pundit::Authorization
  include CoercesPaginationParams

  before_action :prepare_exception_notifier

  helper_method :current_session
  helper_method :current_user
  helper_method :current_locale
  helper_method :from_mixin_messenger?
  helper_method :requesting_modal?
  around_action :with_locale

  rescue_from Pundit::NotAuthorizedError, with: :user_not_authorized

  add_flash_types :success, :warning, :danger, :info

  private

  def authenticate_user!
    redirect_to root_path if current_user.blank?
  end

  def current_user
    @current_user ||= current_session&.user
  end

  def current_session
    return if session[:current_session_id].blank?

    @current_session ||= Session.find_by(uuid: session[:current_session_id])
  end

  def user_sign_in(user_session)
    session[:current_session_id] = user_session.uuid
  end

  def user_sign_out
    session[:current_session_id] = nil
    @current_user = nil
    @current_session = nil
  end

  def with_locale(&)
    current_user.update(locale: current_locale) if current_user && current_locale && current_user.locale != current_locale
    locale = current_user&.locale || current_locale&.to_sym || I18n.default_locale
    I18n.with_locale(locale, &)
  end

  def from_mixin_messenger?
    request&.user_agent&.match?(/Mixin|Links/)
  end

  def bot_request?
    request.head? || request.user_agent.blank? || Browser.new(request.user_agent).bot?
  end

  def record_impression(impressionable, message = nil)
    return if bot_request?

    if message.nil?
      impressionist impressionable
    else
      impressionist impressionable, message
    end
  end

  def current_locale
    @current_locale ||= session[:current_locale].presence || current_user&.locale.presence || browser_locale.presence || I18n.default_locale
  end

  def requesting_modal?
    request.headers["Turbo-Frame"] == "modal"
  end

  def prepare_exception_notifier
    request.env["exception_notifier.exception_data"] = {
      current_user:
    }
  end

  def safe_return_to(fallback = root_path)
    url_from(params[:return_to]) || fallback
  end

  def user_not_authorized
    respond_to do |format|
      format.html { redirect_to root_path, alert: t("not_authorized", default: "Not authorized") }
      format.turbo_stream { head :forbidden }
      format.any { head :forbidden }
    end
  end

  def pundit_user
    current_user
  end

  def render_not_found_page
    @page_title = "404"
    render "errors/not_found", status: :not_found, formats: [ :html ]
  end
end
