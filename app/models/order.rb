# frozen_string_literal: true

# == Schema Information
#
# Table name: orders
# Database name: primary
#
#  id         :bigint           not null, primary key
#  citer_type :string
#  item_type  :string
#  order_type :integer
#  state      :string
#  total      :decimal(, )
#  value_btc  :decimal(, )
#  value_usd  :decimal(, )
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  asset_id   :uuid
#  buyer_id   :bigint
#  citer_id   :integer
#  item_id    :bigint
#  seller_id  :bigint
#  trace_id   :uuid
#
# Indexes
#
#  idx_orders_buyer_item_type_unique        (order_type,buyer_id,item_type,item_id) UNIQUE WHERE (order_type = ANY (ARRAY[0, 3]))
#  index_orders_on_asset_id                 (asset_id)
#  index_orders_on_buyer_id                 (buyer_id)
#  index_orders_on_citer_type_and_citer_id  (citer_type,citer_id)
#  index_orders_on_item_type_and_item_id    (item_type,item_id)
#  index_orders_on_seller_id                (seller_id)
#  index_orders_on_state_paid               (id) WHERE ((state)::text = 'paid'::text)
#  index_orders_on_trace_id                 (trace_id)
#

class Order < ApplicationRecord
  PLATFORM_RATIO = 0.1

  include AASM
  include Notifiable
  include Orders::Distributable

  belongs_to :buyer, class_name: "User"
  belongs_to :seller, class_name: "User"
  belongs_to :citer, polymorphic: true, optional: true
  belongs_to :item, polymorphic: true, counter_cache: true
  belongs_to :payment, foreign_key: :trace_id, primary_key: :trace_id, inverse_of: :order
  belongs_to :currency, primary_key: :asset_id, foreign_key: :asset_id, inverse_of: :orders
  belongs_to :kernel_output, primary_key: :request_id, foreign_key: :trace_id, inverse_of: false, optional: true

  has_many :transfers, as: :source, dependent: :restrict_with_exception

  before_validation :setup_attributes, on: :create

  # prevent duplicated buy order
  validates :order_type, uniqueness: { scope: %i[order_type buyer_id item_id item_type], if: -> { buy_article? || buy_collection? } }
  validates :total, presence: true
  validates :trace_id, uniqueness: true
  validate :ensure_total_sufficient, on: :create

  enum :order_type, { buy_article: 0, reward_article: 1, cite_article: 2, buy_collection: 3 }

  after_create :subscribe_comments_for_buyer, :broadcast_to_views
  after_create_commit :update_cache_async, :notify_async, :distribute_async, :track_posthog_event

  before_destroy :destroy_notifications

  def broadcast_to_views
    broadcast_to_article_views if item.is_a?(Article)
  end

  def broadcast_to_article_views
    I18n.with_locale buyer.locale do
      broadcast_replace_later_to "user_#{buyer.mixin_uuid}", target: "article_#{item.uuid}_content", partial: "articles/content", locals: { article: item, user: buyer } if buy_article?

      broadcast_replace_later_to "user_#{buyer.mixin_uuid}", target: "article_#{item.uuid}_buyers", partial: "articles/buyers", locals: { article: item, user: buyer }
      broadcast_replace_later_to "user_#{buyer.mixin_uuid}", target: "article_#{item.uuid}_comments_card", partial: "articles/comments_card", locals: { article: item, user: buyer }
      broadcast_remove_to "user_#{buyer.mixin_uuid}", target: "#{item.uuid}_pre_order_modal"
    end
  rescue PG::InvalidParameterValue => e
    Rails.logger.error e
    broadcast_replace_later_to "user_#{buyer.mixin_uuid}", target: "toast-slot", partial: "shared/reload"
  end

  aasm column: :state do
    state :paid, initial: true
    state :completed
    state :stale

    event :complete, guard: :all_transfers_generated? do
      transitions from: :paid, to: :completed
    end
  end

  def complete_with_observability!
    if may_complete?
      complete!
    else
      Rails.logger.warn "Order##{id} complete guard failed: all_transfers_generated?=#{all_transfers_generated?}, state=#{state}"
      Rails.error.report(
        StandardError.new("Order#complete guard failed"),
        handled: true,
        severity: :info,
        context: { order_id: id, state: state }
      )
      false
    end
  end

  # The ledger invariant, in one place: the revenue transfers that debit the
  # funding wallet (`payment.wallet_id`) must sum to the full total — minus
  # the platform's own share when the platform wallet funded the payment,
  # since its fee never transfers to itself.
  def all_transfers_generated?
    expected =
      if payment.platform_wallet?
        (total.to_d * (BigDecimal("1") - item.platform_revenue_ratio.to_d)).round(8)
      else
        total.to_d.round(8)
      end

    transfers.where(wallet_id: payment.wallet_id).sum(:amount).to_d.round(8) >= expected
  end

  def notify
    notify_subscribers
    notify_buyer
  end

  def notify_async
    Orders::NotifyJob.perform_later id
  end

  def notify_subscribers
    return unless order_type.in? %w[buy_article reward_article buy_collection]

    notify!(follower_notifier, recipient: Notifiers::Audience.subscribed_to(buyer), order: self)
  end

  def notify_buyer
    return unless order_type.in? %w[buy_article reward_article buy_collection]

    notify!(OrderCreatedNotifier, recipient: buyer, order: self)
  end

  def subscribe_comments_for_buyer
    buyer.create_action :commenting_subscribe, target: article
  end

  def article
    item if item.is_a? Article
  end

  def update_cache_async
    Orders::UpdateCacheJob.perform_later id
  end

  def update_cache
    item.update_revenue if item.is_a?(Article)
  end

  has_many :noticed_events, as: :record, dependent: :destroy, class_name: "Noticed::Event"

  def destroy_notifications
    noticed_events.destroy_all
  end

  def price_tag
    [ format("%.8f", total), currency&.symbol ].join(" ")
  end

  private

  # The follower-facing event for what the buyer just did — the audience (the
  # buyer's followers) is the same for all three.
  def follower_notifier
    if reward_article?
      ArticleRewardedNotifier
    elsif buy_article?
      ArticleBoughtNotifier
    else
      CollectionBoughtNotifier
    end
  end

  def setup_attributes
    amount = payment.amount.round(8)

    self.currency = if cite_article?
                      payment.currency
    else
                      item.currency
    end
    assign_attributes(
      buyer: payment.payer,
      seller: item.author,
      total: amount,
      value_btc: currency.price_btc.to_d * amount,
      value_usd: currency.price_usd.to_d * amount
    )
  end

  def ensure_total_sufficient
    errors.add(:total, "insufficient") if (buy_article? || buy_collection?) && total.floor(8) < item.price.floor(8)
  end

  def self.ransackable_attributes(_auth_object = nil)
    %w[id buyer_id trace_id asset_id order_type state created_at]
  end

  def self.ransackable_associations(_auth_object = nil)
    %w[buyer item payment]
  end

  def track_posthog_event
    return unless buyer.present?

    event_name = case order_type
    when "buy_article" then "article_purchased"
    when "reward_article" then "article_rewarded"
    when "buy_collection" then "collection_purchased"
    else return
    end

    properties = {
      value_usd: value_usd&.to_f,
      asset_id: asset_id,
      order_type: order_type
    }
    properties[:article_uuid] = item.uuid if item.is_a?(Article)
    properties[:collection_uuid] = item.uuid if item.respond_to?(:uuid) && !item.is_a?(Article)

    PostHog.capture(
      distinct_id: buyer.posthog_distinct_id,
      event: event_name,
      properties: properties
    )
  end
end
