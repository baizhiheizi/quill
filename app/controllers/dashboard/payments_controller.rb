# frozen_string_literal: true

class Dashboard::PaymentsController < Dashboard::BaseController
  def index
    # Eager-load `:currency` for the partial at
    # `app/views/dashboard/payments/_payment.html.erb` which reads
    # `payment.currency.icon_url` and `payment.price_tag` (which itself uses
    # `currency.symbol`).
    @pagy, @payments = pagy current_user.payments.includes(:currency).order(created_at: :desc)
    # The same partial also reads `payment.article` (then `article.author`)
    # or `payment.collection` per row — memo-decoded `find_by`s, not
    # associations, so the include above cannot cover them. `prime_memo_items!`
    # answers the page in two batched SELECTs (articles + authors,
    # collections) instead of up to two per row.
    Payment.prime_memo_items!(@payments)
  end
end
