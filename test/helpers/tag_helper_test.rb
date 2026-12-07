# frozen_string_literal: true

require "test_helper"

# Pins `TagHelper#viewer_subscribed_to_tag?`, the check the tag subscribe
# button partial consults per rendered row. It has two answer paths: the
# controller-primed id set (`@preloaded_subscribe_tag_ids`, built once per
# page by `ViewerActionSets#ids_for`) and a live per-row check for surfaces
# nobody primes (single-tag pages, turbo-stream frames). The path selection
# hinges on the ivar name — a rename would silently turn every list row back
# into one SELECT per row — so both paths are pinned, including the no-query
# contract of the primed path.
class TagHelperTest < ActionView::TestCase
  setup do
    @viewer = users(:author)
    @tag = tags(:web3)
  end

  def current_user
    @viewer
  end

  test "answers from the primed set" do
    @viewer.create_action(:subscribe, target: @tag)
    @preloaded_subscribe_tag_ids = Set[@tag.id]

    assert viewer_subscribed_to_tag?(@tag)
  end

  test "primed set answers no for an unsubscribed tag" do
    @viewer.create_action(:subscribe, target: @tag)
    @preloaded_subscribe_tag_ids = Set[@tag.id]

    assert_not viewer_subscribed_to_tag?(tags(:tech_zh))
  end

  test "primed path issues no actions query" do
    @viewer.create_action(:subscribe, target: @tag)
    @preloaded_subscribe_tag_ids = Set[@tag.id]

    queries = capture_sql do
      assert viewer_subscribed_to_tag?(@tag)
      assert_not viewer_subscribed_to_tag?(tags(:tech_zh))
    end

    assert_empty queries.grep(/FROM "actions"/),
      "the primed path must answer from the set, not re-query the actions table"
  end

  test "falls back to the live per-row check when no set was primed" do
    @viewer.create_action(:subscribe, target: @tag)

    assert viewer_subscribed_to_tag?(@tag)
    assert_not viewer_subscribed_to_tag?(tags(:tech_zh))
  end
end
