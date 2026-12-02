# frozen_string_literal: true

require "test_helper"

# Pins the `after_save` gating on Article (app/models/article.rb): WHICH edits
# generate an ArticleSnapshot (content / title / intro / published_at, never on
# drafts) and WHICH edits re-detect the locale (content edits only).
#
# Fixture note: rich-text bodies loaded from action_text/rich_texts.yml are
# byte-unstable under ActionText's dirty comparison — the YAML block scalar
# carries a trailing newline that `serialize` does not reproduce on the next
# save — so `content.changed?` is true on a freshly loaded fixture even though
# nothing was edited. Production rows written through `content=` are stable.
# The setup below therefore writes the content once (exactly the production
# write path) to establish a clean `content.changed? == false` baseline. That
# setup save itself generates one snapshot and enqueues one
# Articles::DetectLocaleJob; every assertion below is a delta from there.
class ArticleGatingTest < ActiveSupport::TestCase
  setup do
    @article = articles(:published_paid)
    @article.update!(content: "gating baseline body")
  end

  # === generate_snapshot gating (which edits snapshot a published article) ===

  test "editing content generates a snapshot of the new body" do
    assert_difference -> { @article.snapshots.count }, +1 do
      @article.update!(content: "an edited body worth auditing")
    end

    assert_equal @article.content_body, @article.snapshots.order(:id).last.raw["content"]
  end

  test "editing the title generates a snapshot" do
    assert_difference -> { @article.snapshots.count }, +1 do
      @article.update!(title: "Renamed title, same body")
    end
  end

  test "editing the intro generates a snapshot" do
    assert_difference -> { @article.snapshots.count }, +1 do
      @article.update!(intro: "A rewritten intro line.")
    end
  end

  test "editing published_at generates a snapshot" do
    assert_difference -> { @article.snapshots.count }, +1 do
      @article.update!(published_at: 1.hour.ago)
    end
  end

  test "editing a non-snapshot attribute neither snapshots nor re-detects the locale" do
    # price is not frozen once published (only asset_id and collection fields
    # are) and is deliberately absent from should_generate_snapshot? — raising
    # a price must not fabricate an audit snapshot.
    assert_no_difference -> { @article.snapshots.count } do
      assert_no_enqueued_jobs only: Articles::DetectLocaleJob do
        @article.update!(price: 0.01)
      end
    end
  end

  test "a draft never snapshots, even when its content changes" do
    draft = articles(:draft)

    assert_no_difference -> { draft.snapshots.count } do
      draft.update!(content: "draft body churn")
    end
  end

  # === detect_locale_async gating (content edits only) ===

  test "a content edit enqueues Articles::DetectLocaleJob for the article" do
    assert_enqueued_with job: Articles::DetectLocaleJob, args: [ @article.uuid ] do
      @article.update!(content: "body that should re-detect the locale")
    end
  end

  test "a title edit does not re-detect the locale" do
    assert_no_enqueued_jobs only: Articles::DetectLocaleJob do
      @article.update!(title: "Title-only change")
    end
  end
end
