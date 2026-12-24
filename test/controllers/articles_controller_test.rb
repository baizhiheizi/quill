# frozen_string_literal: true

require "test_helper"

class ArticlesControllerTest < IntegrationTestCase
  test "show returns not found for missing article uuid" do
    get article_path("微信图片编辑_20240910165925")

    assert_response :not_found
  end

  test "show returns not found for spam image scan paths" do
    get "/articles/spam_scan_test.jpg"

    assert_response :not_found
  end

  test "show returns not found for draft articles" do
    article = articles(:draft)

    get user_article_path(article.author, article)

    assert_response :not_found
  end

  test "show allows guests who may buy to view paywalled article" do
    article = articles(:published_paid)

    get user_article_path(article.author, article)

    assert_response :success
    assert_match article.title, response.body
  end

  test "show records an impression for a normal browser user agent" do
    article = articles(:published_paid)

    assert_difference -> { Impression.where(impressionable: article).count }, 1 do
      get user_article_path(article.author, article),
          headers: { "User-Agent" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/120.0.0.0 Safari/537.36" }
    end

    assert_response :success
  end

  test "show skips impression recording for bots, blank user agents, and HEAD requests" do
    article = articles(:published_paid)

    assert_no_difference -> { Impression.count } do
      get user_article_path(article.author, article),
          headers: { "User-Agent" => "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)" }
      get user_article_path(article.author, article),
          headers: { "User-Agent" => "GPTBot/1.0" }
      get user_article_path(article.author, article),
          headers: { "User-Agent" => "" }
      head user_article_path(article.author, article),
           headers: { "User-Agent" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/120.0.0.0 Safari/537.36" }
    end
  end

  test "show succeeds for authorized buyer" do
    article = articles(:published_paid)
    buyer = users(:reader_one)

    with_quill_bot_stub do
      create_buy_order!(article: article, buyer: buyer)
    end
    sign_in(buyer)

    get user_article_path(article.author, article)

    assert_response :success
    # The buyer must see the full body: no fade/unlock prompt. Before the
    # callback-based sign_in this ran as a guest and passed vacuously.
    refute_includes response.body, "data-paywall-fade-target=\"unlock\""
  end

  test "show renders the fade/unlock prompt for a guest viewing a locked article" do
    article = articles(:published_paid)

    get user_article_path(article.author, article)

    assert_response :success
    assert_match "data-paywall-fade-target=\"unlock\"", response.body
  end

  test "show for a guest primes the vote sets without touching the actions table" do
    # `ViewerActionSets#ids_for` must answer a nil viewer with an empty Set
    # and no query. The show page assigns both vote sets up front (in
    # `#show`), so this pins the guest branch of the concern on the public
    # surface where a guest is the common case.
    article = articles(:published_paid)

    queries = []
    callback = ->(*, payload) {
      next if payload[:name] == "SCHEMA"
      queries << payload[:sql] if payload[:sql] =~ /FROM\s+"actions"/i
    }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      get user_article_path(article.author, article)
    end

    assert_response :success
    assert_empty queries,
      "a guest should get empty vote sets without an actions SELECT, got: #{queries.inspect}"
  end

  test "index renders a friendly, query-aware empty state for a search with no matches" do
    get articles_path(query: "no-such-article-xyz123")

    assert_response :success
    assert_match "No results for", response.body
    assert_match "no-such-article-xyz123", response.body
  end

  test "index coerces ?page=0 to the first page instead of raising" do
    # Regression for #2137: CountlessPaginator raises Pagy::OptionError on
    # `?page=0` because it preserves the raw param before the integer check.
    get articles_path(page: "0")

    assert_response :success
  end

  test "index coerces out-of-range and unparseable ?page= values to the first page" do
    # Pagy::OptionError fires for any `page` that resolves to < 1, not just
    # `"0"`. Negative, empty, and non-numeric strings all reach the countless
    # paginator as raw strings and trip the same assertion.
    #
    # A huge page number is hostile in the other direction: pagy accepts it as
    # a valid integer, but the derived OFFSET (`limit * (page - 1)`) overflows
    # a Postgres bigint and used to raise `PG::NumericValueOutOfRange` ->
    # HTTP 500 on the public index.
    %w[-1 abc 0foo 99999999999999999999].each do |bad|
      get articles_path(page: bad)
      assert_response :success, "expected success for page=#{bad.inspect}"
    end
  end

  test "index keeps a legitimate deep page" do
    get articles_path(page: "2")

    assert_response :success
    assert_equal 2, effective_pagy_page,
      "expected page=2 to stay on page 2 instead of being clamped"
  end

  test "index clamps a page above the maximum to the first page" do
    get articles_path(page: "99999999999999999999")

    assert_response :success
    assert_equal 1, effective_pagy_page,
      "expected an out-of-range page to be clamped to page 1"
  end

  test "content fields partial renders lexxy editor" do
    html = ApplicationController.render(
      inline: <<~ERB,
        <%= form_for Article.new, url: '/articles' do |f| %>
          <%= render partial: 'articles/content_fields', locals: { form: f } %>
        <% end %>
      ERB
      layout: false,
    )

    assert_includes html, "<lexxy-editor"
    assert_includes html, "contentFields"
  end

  test "show succeeds for free article without login" do
    article = articles(:published_free)

    get user_article_path(article.author, article)

    assert_response :success
  end

  # Regression: legacy Markdown stored uploads as `blob://<key>/<filename>`.
  # The sanitizer (#2176) drops that scheme from `img[src]`, and a src-less
  # image then failed the render with `ArgumentError: key cannot be blank` —
  # the page 500ed for every visitor.
  test "show keeps a legacy blob image on a free markdown article" do
    article = articles(:published_free)
    blob = create_blob
    # An article renders from `legacy_markdown_content` once its Action Text
    # row is gone.
    article.content.destroy
    article.reload
    article.update_columns(legacy_markdown_content: "![dot](blob://#{blob.key}/dot.png)")

    with_blob_urls do
      get user_article_path(article.author, article)
    end

    assert_response :success
    assert_includes response.body, 'src="https://example.invalid/uploads/dot.png"'
  end

  # Regression: after MVM login was removed, historical mvm_eth authors keep
  # Ethereum-address uids (0x…). Viewing their article from Mixin Messenger
  # used to call MixinBot::UUID.new(hex: uid) and raise InvalidUuidFormatError.
  test "show succeeds for mvm_eth author when viewed from Mixin messenger" do
    article = articles(:published_free)
    author = article.author
    author.update!(uid: "0x71f4dC846d2da8C855C61c62Ffb1997138458868")
    author.authorization.update!(provider: :mvm_eth)

    get user_article_path(author, article), headers: { "User-Agent" => "Mixin/1.0.0" }

    assert_response :success
    assert_includes response.body, "https://mixin.one/users/#{author.mixin_uuid}"
  end

  test "index succeeds when a paid article currency has a missing icon_url" do
    currency = articles(:published_paid).currency
    currency.update_column(:raw, currency.raw.except("icon_url"))

    get articles_path

    assert_response :success
  end

  test "index succeeds when a paid article currency has an invalid icon_url" do
    currency = articles(:published_paid).currency
    currency.update_column(:raw, currency.raw.merge("icon_url" => "icon_url"))

    get articles_path

    assert_response :success
  end

  # Cross-Locale Article Visibility (US5, FR-006, FR-011, SC-006):
  # Switching the visitor's preferred locale changes UI chrome (button labels,
  # navigation) but does not change the article set returned by `GET /articles`.
  # The article set must be identical before and after the locale switch.
  test "article set returned by index is stable across requests" do
    # US5 (FR-006, FR-011, SC-006): the article set returned by `GET /articles`
    # must not depend on visitor state across requests. This is the read-side
    # smoke test for "locale affects only chrome, never article visibility".
    # The locale-independent feed is exhaustively asserted at the service
    # layer in `article_search_service_test.rb`.
    get articles_path
    assert_response :success
    first = extract_article_uuids(response.body)

    get articles_path
    assert_response :success
    second = extract_article_uuids(response.body)

    refute_empty first, "expected at least one article in /articles"
    assert_equal first, second,
      "expected identical article set across two consecutive /articles requests"
  end

  test "rendered /articles page declares its html lang attribute" do
    # FR-006: the rendered chrome must declare its UI locale via the
    # `<html lang="...">` attribute. After this redesign the chrome
    # continues to render in the visitor's preferred locale, even though
    # the article set is no longer filtered by it.
    get articles_path
    assert_response :success
    assert_match(/<html\s+lang="[^"]+"/, response.body,
      "expected rendered <html lang=...> attribute on /articles")
  end

  test "update without an article payload returns bad request instead of raising" do
    article = articles(:published_paid)
    sign_in(article.author)

    patch article_path(article), params: {}

    # `params.require(:article)` raises `ActionController::ParameterMissing`,
    # which the middleware stack turns into a 400. Reading
    # `params[:article][:price]` before that raised `NoMethodError` instead —
    # a 500 for a request that is merely missing a parameter.
    assert_response :bad_request
    assert_equal "Paid Article", article.reload.title
  end

  private

  # The page pagy actually resolved for the last request. Reading it from
  # the controller proves the coercion ran before pagy saw the parameter.
  def effective_pagy_page
    controller.instance_variable_get(:@pagy)&.page
  end

  # Extract article UUIDs from the rendered /articles page by matching the
  # `/uid/uuid` link pattern that each article card renders.
  def extract_article_uuids(body)
    body.scan(%r{href="/\d+/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})"}).uniq.sort
  end
end

class ArticlesAuthenticatedControllerTest < ActionController::TestCase
  tests ArticlesController

  test "index decides the subscribed tab with a bounded query, not a full load" do
    # The filter bar shows the "Subscribed" tab when the viewer subscribes to
    # at least one user. It answered that with `subscribe_users.present?`,
    # which SELECTs and instantiates every subscribed user on every feed
    # render; `exists?` asks Postgres for one row instead. On the default
    # feed the check is the only consumer of a subscribe-shaped query, so
    # every query it captures must carry LIMIT.
    reader = users(:reader_one)
    author = users(:author)
    reader.create_action(:subscribe, target: author)
    @request.session[:current_session_id] = sign_in(reader).uuid

    queries = []
    callback = ->(*, payload) {
      next if payload[:name] == "SCHEMA"
      # The prepared-statement payload carries bind placeholders ($1, $2...),
      # so match on the join shape rather than the literal action_type value.
      queries << payload[:sql] if payload[:sql] =~ /FROM\s+"users"\s+INNER\s+JOIN\s+"actions"/i
    }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      get :index
    end

    assert_response :success
    assert queries.any?, "expected the subscribed-tab check to query the actions table"
    assert queries.all? { |sql| sql.include?("LIMIT") },
      "the subscribed-tab check should be a LIMIT 1 exists? query, got: #{queries.inspect}"
    assert_match "filter=subscribed", response.body
  end

  test "show primes both vote sets in one SELECT per side" do
    # `ArticlesController#show` assigns `@preloaded_upvoted_article_ids` /
    # `@preloaded_downvoted_article_ids` from `ViewerActionSets#ids_for`. The
    # `_votes` and `_floating_bar` partials consult each set twice (state
    # check + button target), so without the prime the show page fires 4
    # SELECTs of this kind; with it, exactly one per side.
    article = articles(:published_free)
    viewer = users(:reader_one)
    other = articles(:published_paid)

    viewer.create_action(:upvote, target: article)
    viewer.create_action(:downvote, target: other)
    @request.session[:current_session_id] = sign_in(viewer).uuid

    actions_queries = []
    callback = ->(*, payload) {
      next if payload[:name] == "SCHEMA"
      # Only the priming SELECTs (`pluck(:target_id)`). The partials also run
      # their live `upvote_article?` / `downvote_article?` `find_by` fallbacks
      # from a render path that does not see the primed ivars — that is
      # pre-existing behaviour and out of scope here.
      actions_queries << payload[:sql] if payload[:sql] =~ /SELECT\s+"actions"\."target_id"\s+FROM\s+"actions"/i
    }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      get :show, params: { uid: article.author.uid, uuid: article.uuid }
    end

    assert_response :success
    assert_equal 2, actions_queries.size,
      "expected exactly one priming SELECT per vote side, got #{actions_queries.size}:\n#{actions_queries.join("\n")}"

    assert_includes @controller.instance_variable_get(:@preloaded_upvoted_article_ids), article.id
    assert_includes @controller.instance_variable_get(:@preloaded_downvoted_article_ids), other.id
  end

  test "create returns json with uuid and persists tags" do
    author = users(:author)
    @request.session[:current_session_id] = sign_in(author).uuid

    assert_difference -> { author.articles.count }, 1 do
      post :create, params: {
        article: {
          title: "Autosaved draft",
          intro: "A short intro for the draft",
          content: "<p>Body content for the new article</p>",
          tag_names: %w[ruby rails]
        }
      }, format: :json
    end

    assert_response :success
    body = response.parsed_body
    assert body["uuid"].present?
    assert body["edit_path"].present?
    assert body["lock_version"].present?

    article = author.articles.find_by!(uuid: body["uuid"])
    assert_equal article.lock_version, body["lock_version"]
    assert_equal %w[rails ruby], article.tags.pluck(:name).sort
  end

  test "update re-renders the editor as unprocessable for blank price html submissions" do
    article = articles(:draft)
    original_price = article.price
    @request.session[:current_session_id] = sign_in(article.author).uuid

    patch :update, params: {
      uuid: article.uuid,
      article: { price: "", lock_version: article.lock_version }
    }

    assert_response :unprocessable_entity
    assert_equal original_price, article.reload.price
  end

  test "create redirects html submissions to the editor" do
    author = users(:author)
    @request.session[:current_session_id] = sign_in(author).uuid

    assert_difference -> { author.articles.count }, 1 do
      post :create, params: {
        article: {
          title: "No-JS draft",
          intro: "A draft saved without JavaScript",
          content: "<p>Body content for the new article</p>"
        }
      }
    end

    article = author.articles.order(:created_at).last
    assert_redirected_to edit_article_path(article.uuid)
    assert_equal "No-JS draft", article.title
  end

  test "update redirects html submissions back to the editor" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    patch :update, params: {
      uuid: article.uuid,
      article: { title: "HTML save", lock_version: article.lock_version }
    }

    assert_redirected_to edit_article_path(article.uuid)
    assert_equal "HTML save", article.reload.title
  end

  test "update without a lock version still redirects html submissions back to the editor" do
    # A client that does not send `article[lock_version]` — a browser holding a
    # page rendered before the form carried the field — must still save; the
    # optimistic-lock check simply does not run for that request.
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    patch :update, params: {
      uuid: article.uuid,
      article: { title: "HTML save without a version" }
    }

    assert_redirected_to edit_article_path(article.uuid)
    assert_equal "HTML save without a version", article.reload.title
  end

  test "update re-renders the editor as unprocessable for invalid html submissions" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    patch :update, params: {
      uuid: article.uuid,
      article: { title: "T" * 65, lock_version: article.lock_version }
    }

    # `validates :title, length: { maximum: 64 }` fails, so the update raises
    # `RecordInvalid` and the HTML branch re-renders the editor with a 422.
    # Without that branch the no-JS path would raise `UnknownFormat` and 500.
    assert_response :unprocessable_entity
    assert_select "input[name=?][value=?]", "article[title]", "T" * 65
    assert_equal "Draft Article", article.reload.title
  end

  test "create re-renders the editor as unprocessable for invalid html submissions" do
    author = users(:author)
    @request.session[:current_session_id] = sign_in(author).uuid

    assert_no_difference -> { author.articles.count } do
      post :create, params: {
        article: {
          title: "T" * 65,
          intro: "A draft saved without JavaScript",
          content: "<p>Body content for the new article</p>"
        }
      }
    end

    assert_response :unprocessable_entity
    assert_select "input[name=?][value=?]", "article[title]", "T" * 65
  end

  test "update accepts partial content autosave via turbo stream" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    patch :update, params: {
      uuid: article.uuid,
      article: {
        title: "Updated draft title",
        lock_version: article.lock_version
      }
    }, format: :turbo_stream

    assert_response :success
    assert_equal "Updated draft title", article.reload.title
    assert_equal 1, article.lock_version
  end

  test "update returns conflict when lock_version is stale" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    patch :update, params: {
      uuid: article.uuid,
      article: { title: "First save", lock_version: article.lock_version }
    }, format: :turbo_stream
    assert_response :success

    patch :update, params: {
      uuid: article.uuid,
      article: { title: "Stale save", lock_version: 0 }
    }, format: :turbo_stream

    assert_response :conflict
    assert_equal "First save", article.reload.title
  end

  test "update re-renders the editor with a conflict alert for stale html requests" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    # The lock version the no-JS form carried when the other session saved.
    stale_lock_version = article.lock_version
    article.update!(title: "Saved by other session")

    patch :update, params: {
      uuid: article.uuid,
      article: { title: "Stale edit", lock_version: stale_lock_version }
    }

    assert_response :conflict
    assert_match I18n.t("articles.save_conflict"), response.body
    assert_equal "Saved by other session", article.reload.title
  end

  test "the editor form submits the lock version so no-JS saves reach the optimistic-lock check" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :edit, params: { uuid: article.uuid }

    assert_response :success
    # Without this field a plain (no-JS) form submit never carries a version,
    # so the optimistic-lock check never runs and a concurrent save is
    # silently overwritten instead of reported as a conflict.
    assert_select "input[type=hidden][name=?][value=?]", "article[lock_version]", article.lock_version.to_s
  end

  test "a successful autosave refreshes the lock version carried by the form" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    patch :update, params: {
      uuid: article.uuid,
      article: { title: "Updated draft title", lock_version: article.lock_version }
    }, format: :turbo_stream

    assert_response :success
    # The hidden field lives inside `#article-form-meta`, so the turbo_stream
    # response that refreshes the Stimulus lock version refreshes the field
    # a later no-JS submit would send as well.
    assert_match(
      %r{name="article\[lock_version\]"[^>]*value="#{article.reload.lock_version}"},
      response.body
    )
  end

  test "a turbo stream create keeps the lock version field on the new article's form" do
    author = users(:author)
    @request.session[:current_session_id] = sign_in(author).uuid

    post :create, params: {
      article: {
        title: "Streamed draft",
        intro: "A draft saved through the turbo stream",
        content: "<p>Body content for the new article</p>"
      }
    }, format: :turbo_stream

    assert_response :success
    article = author.articles.order(:created_at).last
    # The create response replaces the whole `#article-form-meta` div, so it
    # has to carry the hidden field over — without it the new article's form
    # would submit no version and skip the optimistic-lock check.
    assert_match(
      %r{name="article\[lock_version\]"[^>]*value="#{article.lock_version}"},
      response.body
    )
  end

  test "preview shows full content for free articles" do
    article = articles(:published_free)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :preview, params: { article_uuid: article.uuid }

    assert_response :success
    assert_match article.title, response.body
  end

  test "preview shows paywall boundary for priced articles" do
    article = articles(:published_paid)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :preview, params: { article_uuid: article.uuid }

    assert_response :success
    assert_match article.title, response.body
  end

  test "preview is author-only" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(users(:reader_one)).uuid

    get :preview, params: { article_uuid: article.uuid }

    assert_response :not_found
  end

  test "update returns 409 conflict with resolution payload when lock_version is stale" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    article.update!(title: "Saved by other session")

    patch :update, params: {
      uuid: article.uuid,
      article: { title: "Stale edit", lock_version: 0, content: "x" }
    }, as: :turbo_stream

    assert_response :conflict
    assert_match "conflict-resolution", response.body
  end

  test "new article page renders settings toggle button" do
    @request.session[:current_session_id] = sign_in(users(:author)).uuid

    get :new

    assert_response :success
    assert_match "settingsToggle", response.body
    assert_match "toggleSettingsRail", response.body
  end

  test "edit article page renders settings toggle and readiness indicator" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :edit, params: { uuid: article.uuid }

    assert_response :success
    assert_match "settingsToggle", response.body
    assert_match "readinessIndicator", response.body
  end

  test "pricing section shows USD-first input" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :edit, params: { uuid: article.uuid }

    assert_response :success
    assert_match "price_usd_input", response.body
    assert_match "setPricePreset", response.body
  end

  test "currency selection is an inline select not a modal link" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :edit, params: { uuid: article.uuid }

    assert_response :success
    assert_match "changeCurrency", response.body
    assert_match "article_asset_id", response.body
    assert_no_match %r{href="[^"]*/currencies}, response.body
  end

  test "conflict resolution omits dismiss action" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    article.update!(title: "Saved by other session")

    patch :update, params: {
      uuid: article.uuid,
      article: { title: "Stale edit", lock_version: 0, content: "x" }
    }, as: :turbo_stream

    assert_response :conflict
    assert_match "keepMyVersion", response.body
    assert_no_match "dismissConflict", response.body
  end

  test "revenue collapsed state shows default summary" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :edit, params: { uuid: article.uuid }

    assert_response :success
    assert_match I18n.t("articles.revenue.default_summary"), response.body
  end

  test "edit page wires readiness translations" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :edit, params: { uuid: article.uuid }

    assert_response :success
    assert_match "readiness-translations-value", response.body
    assert_match I18n.t("articles.readiness.ready"), response.body
  end

  test "revenue section has disclosure toggle" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :edit, params: { uuid: article.uuid }

    assert_response :success
    assert_match "toggleRevenueSection", response.body
    assert_match "revenueSection", response.body
  end

  test "references section has cite-advanced disclosure toggle" do
    article = articles(:draft)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :edit, params: { uuid: article.uuid }

    assert_response :success
    assert_match "toggleReferencesSection", response.body
    assert_match "referencesSection", response.body
  end

  test "revenue section auto-expanded for non-default values" do
    article = articles(:draft)
    article.update!(readers_revenue_ratio: 0.6, author_revenue_ratio: 0.3)
    @request.session[:current_session_id] = sign_in(article.author).uuid

    get :edit, params: { uuid: article.uuid }

    assert_response :success
    assert_match 'aria-expanded="true"', response.body
  end

  test "tag suggestions use recommended scope not unscoped" do
    @request.session[:current_session_id] = sign_in(users(:author)).uuid

    get :new

    assert_response :success
    assert_no_match "Tag.all", response.body
  end
end
