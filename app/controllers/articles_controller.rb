# frozen_string_literal: true

class ArticlesController < ApplicationController
  before_action :authenticate_user!, only: %i[new create edit update preview]
  before_action :load_article, only: %i[edit update preview]
  layout :public_or_editor_layout

  def index
    @query = params[:query]
    @filter = params[:filter] || "default"
    @time_range = params[:time_range]
    @time_range ||= "week" if @filter == "revenue"
    @tag = Tag.find_by name: params[:tag].to_s.strip

    articles = ArticleSearchService.call(params.merge(current_user:))

    @pagy, @articles = pagy(:countless, articles.with_attached_cover)
    @active_page = "home"

    respond_to do |format|
      format.html
      format.turbo_stream
      format.rss do
        articles = ArticleSearchService.call(filter: "lately")

        @pagy, @articles = pagy(:countless, articles.with_attached_cover)
        render layout: false
      end
    end
  end

  def show
    @article = Article.with_show_associations.without_drafted.find_by(uuid: params[:uuid])
    return render_not_found_page if @article.blank?

    authorize @article, :show?

    @page_title = "#{@article.title} - #{@article.author.name}"
    @page_image = @article.thumb_url
    @page_description = @article.intro

    # Prime the action_store / order-count / readers queries so the
    # partials (`_votes`, `_floating_bar`, `_buyers`) read preloaded values
    # instead of firing a SELECT per call. The viewer's upvote/downvote sets
    # come from `ViewerActionSets#ids_for`; see the helper methods below for
    # the order-count and readers breakdown. The random-readers sample is
    # skipped when there are no readers — there's nothing to render in
    # that branch of the partial.
    @preloaded_upvoted_article_ids = ids_for(:upvote_article)
    @preloaded_downvoted_article_ids = ids_for(:downvote_article)
    preloaded_buy_orders_count
    preloaded_reward_orders_count
    preloaded_readers_count
    preloaded_random_readers

    record_impression @article, @article.authorized?(current_user) ? "full" : "partial"
  end

  def new
    collection = current_user.collections.find_by(uuid: params[:collection_id])
    @article = current_user.articles.new(collection: collection)
    assign_new_article_defaults!(@article)
  end

  def edit
  end

  def create
    @article = current_user.articles.new create_article_params

    saved = false
    ActiveRecord::Base.transaction do
      saved = @article.save
      CreateTagService.call(@article, tag_names_param) if saved
    end

    respond_to do |format|
      if saved
        @article.reload
        PostHog.capture(
          distinct_id: current_user.posthog_distinct_id,
          event: "article_created",
          properties: {
            article_uuid: @article.uuid,
            is_free: @article.free?,
            has_collection: @article.collection_id.present?
          }
        )
        format.html { redirect_to edit_article_path(@article.uuid) }
        format.json do
          render json: {
            uuid: @article.uuid,
            edit_path: edit_article_path(@article.uuid),
            lock_version: @article.lock_version
          }
        end
        format.turbo_stream { render :create }
      else
        format.html { render :new, status: :unprocessable_entity, layout: "editor" }
        format.json { render json: { errors: @article.errors.full_messages }, status: :unprocessable_entity }
        format.turbo_stream { render :create, status: :unprocessable_entity }
      end
    end
  end

  def update
    ActiveRecord::Base.transaction do
      CreateTagService.call(@article, tag_names_param) if params.dig(:article, :tag_names)
      @article.update! update_article_params
    end

    respond_to do |format|
      format.html { redirect_to edit_article_path(@article.uuid) }
      format.turbo_stream
      format.json do
        render json: {
          uuid: @article.uuid,
          lock_version: @article.lock_version,
          updated_at: @article.updated_at.iso8601
        }
      end
    end
  rescue ActiveRecord::RecordInvalid
    respond_to do |format|
      format.html { render :edit, status: :unprocessable_entity, layout: "editor" }
      format.turbo_stream { render status: :unprocessable_entity }
      format.json { render json: { errors: @article.errors.full_messages }, status: :unprocessable_entity }
    end
  rescue ActiveRecord::StaleObjectError
    @article.reload
    respond_to do |format|
      format.html do
        flash.now[:alert] = I18n.t("articles.save_conflict")
        render :edit, status: :conflict, layout: "editor"
      end
      format.turbo_stream { render :update_conflict, status: :conflict }
      format.json do
        render json: {
          conflict: true,
          lock_version: @article.lock_version,
          errors: [ I18n.t("articles.save_conflict") ]
        }, status: :conflict
      end
    end
  end

  def preview
    @preview_user = nil
  end

  def share
    @article = Article.published.find_by uuid: params[:article_uuid]
    if @article.present?
      record_impression @article, "share"
    else
      render_not_found_page
    end
  end

  private

  def public_or_editor_layout
    action_name.in?(%w[new edit preview]) ? "editor" : "public"
  end

  # `@preloaded_upvoted_article_ids` / `@preloaded_downvoted_article_ids` are
  # primed in `#show` via `ViewerActionSets#ids_for`. They replace the
  # `user.upvote_article?(article)` calls in `articles/_votes.html.erb` and
  # `articles/_floating_bar.html.erb` — that action_store helper does
  # `Action.find_by(...).present?` which is 1 SELECT per call, and each of
  # those partials consults it twice (state-check + button target), so the
  # show page fires 4 SELECTs of this kind before any other work. With the
  # prime we collapse all upvoted/downvoted-id lookups for the show view to a
  # single SELECT per side.

  # Combined buy/reward order count for `@article` in a single grouped
  # query. Replaces `article.buy_orders.count` + `article.reward_orders.count`
  # in `articles/_buyers.html.erb` (2 SELECTs → 1).
  #
  # Returns 0 (not nil) when no matching orders exist so the view can do
  # `>= 0` arithmetic without nil guards. The grouped query runs at most
  # once per request — both `preloaded_buy_orders_count` and
  # `preloaded_reward_orders_count` consult the same memoized
  # `@preloaded_buy_reward_counts` Hash.
  def preloaded_buy_orders_count
    preloaded_buy_reward_counts
    @buy_orders_count
  end

  # See `preloaded_buy_orders_count` — same grouped query, reward side.
  def preloaded_reward_orders_count
    preloaded_buy_reward_counts
    @reward_orders_count
  end

  # Memoized grouped buy/reward counts for `@article`. Both helper methods
  # above call this; the actual SELECT runs at most once per request.
  def preloaded_buy_reward_counts
    return @preloaded_buy_reward_counts if defined?(@preloaded_buy_reward_counts)

    @preloaded_buy_reward_counts = Order
      .where(item_type: "Article", item_id: @article.id, order_type: %w[buy_article reward_article])
      .group(:order_type)
      .count

    @buy_orders_count = @preloaded_buy_reward_counts["buy_article"] || 0
    @reward_orders_count = @preloaded_buy_reward_counts["reward_article"] || 0
  end

  # Single SELECT that returns the distinct reader count. Replaces
  # `article.readers.exists?` + `article.readers.count` in
  # `articles/_buyers.html.erb` (2 SELECTs → 1).
  def preloaded_readers_count
    return @readers_count if defined?(@readers_count)

    @readers_count = @article.readers.distinct.count
  end

  # Bounded sample of readers with the avatar chain preloaded. Replaces
  # `article.random_readers(24)` in `articles/_buyers.html.erb`. The
  # `shared/_avatar` partial called inside the loop walks the
  # `:avatar_attachment → :blob → :variant_records` chain, so without the
  # preload each of the 24 readers would fire ~3 SELECTs to load their
  # avatar thumbnails.
  #
  # The chain is `User::AVATAR_PRELOADS` — the model constant every avatar
  # surface shares. It lives on the model precisely so a public controller
  # doesn't have to reach into another namespace (or re-type the hash) to
  # preload it.
  def preloaded_random_readers
    return @random_readers if defined?(@random_readers)

    sampled_buyer_ids = @article
      .orders
      .select(:buyer_id)
      .group(:buyer_id)
      .order(Arel.sql("RANDOM()"))
      .limit(24)

    @random_readers = User
      .where(id: sampled_buyer_ids)
      .includes(*User::AVATAR_PRELOADS)
      .to_a
  end

  def create_article_params
    params
      .require(:article)
      .permit(
        :title,
        :content,
        :asset_id,
        :intro,
        :free_content_ratio,
        :author_revenue_ratio,
        :readers_revenue_ratio,
        :references_revenue_ratio,
        :price,
        :cover,
        :collection_id,
        article_references_attributes: %i[
          id
          reference_type
          reference_id
          revenue_ratio
          _destroy
        ]
      )
  end

  def update_article_params
    permitted = %i[
      title
      content
      intro
      cover
      free_content_ratio
      lock_version
    ]

    # `params[:article]` is missing on a request that carries no article
    # payload at all, so read the price through `dig` — `params[:article][:price]`
    # raised `NoMethodError` (HTTP 500) before `params.require(:article)` could
    # turn it into the `ParameterMissing` 400 the request deserves.
    permitted.push(:price) if !@article.published_at? || (!@article.free? && params.dig(:article, :price).to_d.positive?)
    if @article.published_at?
      permitted.push(:collection_id) if @article.collection_revenue_ratio.zero?
    else
      permitted.push(
        :collection_id,
        :author_revenue_ratio,
        :readers_revenue_ratio,
        :references_revenue_ratio,
        :asset_id,
        { article_references_attributes: %i[
          id
          reference_type
          reference_id
          revenue_ratio
          _destroy
        ] }
      )
    end

    params
      .require(:article)
      .permit(permitted)
  end

  def tag_names_param
    Array(params.dig(:article, :tag_names)).compact_blank
  end

  def assign_new_article_defaults!(article)
    return if article.blank?

    article.uuid = SecureRandom.uuid if article.uuid.blank?
    article.asset_id = Currency::BTC_ASSET_ID if article.asset_id.blank?

    default_currency = article.currency || Currency.btc
    return if article.price.present? || default_currency.blank?

    article.price = default_currency.minimal_price_amount
  end

  def load_article
    article_uuid = params[:uuid].presence || params[:article_uuid]
    @article = current_user.articles.find_by uuid: article_uuid
    render_not_found_page if @article.blank?
  end
end
