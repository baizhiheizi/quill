# frozen_string_literal: true

require "test_helper"

# Pins `ArticleHelper#viewer_commenting_subscribed_to?`, the check the
# subscribe-button partial consults per rendered row. It has two answer
# paths: the controller-primed id set (`@preloaded_commenting_subscribe_article_ids`,
# built once per page by `ViewerActionSets#ids_for`) and a live per-row check
# for surfaces nobody primes (single-article pages, turbo-stream frames). The
# path selection hinges on the ivar name — a rename would silently turn every
# list row back into one SELECT per row — so both paths are pinned, including
# the no-query contract of the primed path.
class ArticleHelperTest < ActionView::TestCase
  setup do
    @viewer = users(:author)
    @article = articles(:published_free)
  end

  def current_user
    @viewer
  end

  test "answers from the primed set" do
    @viewer.create_action(:commenting_subscribe, target: @article)
    @preloaded_commenting_subscribe_article_ids = Set[@article.id]

    assert viewer_commenting_subscribed_to?(@article)
  end

  test "primed set answers no even when the viewer acted on the article another way" do
    # An upvote must not read as a commenting subscription: the primed set
    # only holds commenting_subscribe targets, and the helper must trust it
    # instead of re-checking the actions table per row.
    @viewer.create_action(:upvote, target: @article)
    @preloaded_commenting_subscribe_article_ids = Set[]

    assert_not viewer_commenting_subscribed_to?(@article)
  end

  test "primed path issues no actions query" do
    @viewer.create_action(:commenting_subscribe, target: @article)
    @preloaded_commenting_subscribe_article_ids = Set[@article.id]

    queries = capture_sql do
      assert viewer_commenting_subscribed_to?(@article)
      assert_not viewer_commenting_subscribed_to?(articles(:published_paid))
    end

    assert_empty queries.grep(/FROM "actions"/),
      "the primed path must answer from the set, not re-query the actions table"
  end

  test "falls back to the live per-row check when no set was primed" do
    @viewer.create_action(:commenting_subscribe, target: @article)

    assert viewer_commenting_subscribed_to?(@article)
    assert_not viewer_commenting_subscribed_to?(articles(:published_paid))
  end
end
