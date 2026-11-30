# frozen_string_literal: true

class Dashboard::ReadNotificationsController < Dashboard::BaseController
  def new
  end

  def create
    # Noticed 3's bulk `mark_as_read` is a single UPDATE with no callbacks, so
    # the per-row `ActiveJob::SerializationError` rescue this used to carry
    # (a Noticed 1.x artifact) has nothing left to catch.
    current_user.notifications.unread.mark_as_read

    redirect_to dashboard_notifications_path
  end

  def update
    @notification = current_user.notifications.find_by(id: params[:id])
    return head :not_found if @notification.blank?

    @notification.mark_as_read!
  end
end
