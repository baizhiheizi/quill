# frozen_string_literal: true

require "test_helper"

# Controller-level coverage for `Dashboard::PaymentsController#index`, which
# renders the user's payment history table (the read-side of the Write/Read
# workspace, accessed from the Finances rail). Smoke-test that the collection
# renders, respects the pagination default, and eager-loads the currency
# association consumed by the `_payment` partial.
class Dashboard::PaymentsControllerTest < ActionController::TestCase
  tests Dashboard::PaymentsController

  include CommerceHelpers
  include QuillBotStub

  setup do
    @user = users(:author)
    session[:current_session_id] = Session.create!(
      user: @user,
      uuid: SecureRandom.uuid,
      info: { "provider" => "mixin" }
    ).uuid
  end

  test "index renders successfully with no payments" do
    get :index

    assert_response :success
    payments = @controller.instance_variable_get(:@payments)
    assert payments.blank?
  end

  test "index renders payments for the current user" do
    article = articles(:published_paid)
    create_payment!(payer: @user, article: article)

    get :index

    assert_response :success
    payments = @controller.instance_variable_get(:@payments)
    assert payments.any?
    assert_equal @user.mixin_uuid, payments.first.payer_id
  end

  test "index eager-loads the currency association" do
    article = articles(:published_paid)
    create_payment!(payer: @user, article: article)

    get :index

    payments = @controller.instance_variable_get(:@payments)
    payment = payments.first
    assert payment.association(:currency).loaded?,
           "Expected currency to be eager-loaded, got lazy load"
  end

  test "index sets up pagy pagination" do
    article = articles(:published_paid)
    3.times do
      create_payment!(payer: @user, article: article)
    end

    get :index

    assert_response :success
    pagy = @controller.instance_variable_get(:@pagy)
    assert_not_nil pagy
    assert_equal 1, pagy.page
    assert_equal 3, pagy.count
  end

  test "index batches the memo-item article lookups into one SELECT" do
    %w[published_paid published_zh published_ja].each do |fixture_name|
      create_payment!(payer: @user, article: articles(fixture_name), amount: 0.001)
    end

    queries = capture_sql { get :index }

    assert_response :success
    article_queries = queries.count { |q| q.include?('FROM "articles"') }
    assert_equal 1, article_queries,
                 "Expected the page's memo-item lookups to batch into one articles SELECT, got #{article_queries}"

    payments = @controller.instance_variable_get(:@payments)
    payments.each do |payment|
      assert payment.article.association(:author).loaded?,
             "Expected the primed article's author to be preloaded"
    end
  end

  test "index batches the memo-item collection lookups into one SELECT" do
    2.times do
      collection = Collection.create!(
        uuid: SecureRandom.uuid,
        name: "Pin Collection",
        symbol: "PC",
        description: "A collection for the batch pin",
        author: @user,
        asset_id: articles(:published_paid).asset_id,
        price: 0.001,
        revenue_ratio: 0.1,
        state: "listed"
      )
      create_payment!(payer: @user, collection: collection, order_type: "BUY", amount: collection.price)
    end

    queries = capture_sql { get :index }

    assert_response :success
    collection_queries = queries.count { |q| q.include?('FROM "collections"') }
    assert_equal 1, collection_queries,
                 "Expected the page's memo-item lookups to batch into one collections SELECT, got #{collection_queries}"
  end
end
