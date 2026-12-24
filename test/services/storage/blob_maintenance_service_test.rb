# frozen_string_literal: true

require "test_helper"

class Storage::BlobMaintenanceServiceTest < ActiveSupport::TestCase
  test "audit detects missing service references and old unattached orphans" do
    local_blob = create_missing_service_blob
    old_orphan = create_test_blob(created_at: 5.days.ago)
    recent_orphan = create_test_blob(created_at: 1.hour.ago)

    report = Storage::BlobMaintenanceService.audit(older_than: 2.days)

    assert_includes report[:missing_services], "local"
    assert_operator report[:counts_by_service]["local"], :>=, 1
    assert_operator report[:missing_service_unattached_count], :>=, 1
    assert_operator report[:unattached_orphans_count], :>=, 2
    assert local_blob.persisted?
    assert old_orphan.persisted?
    assert recent_orphan.persisted?
  end

  test "purge_unattached purges only old unattached configured blobs by default" do
    old_orphan = create_test_blob(created_at: 5.days.ago)
    recent_orphan = create_test_blob(created_at: 1.hour.ago)
    attached = create_test_blob(created_at: 5.days.ago)
    articles(:published_paid).cover.attach(attached)

    local_blob = create_missing_service_blob

    dry = Storage::BlobMaintenanceService.purge_unattached(older_than: 2.days, dry_run: true)
    assert_equal true, dry[:dry_run]
    assert_operator dry[:purged_configured], :>=, 1
    assert_operator dry[:skipped_missing_service], :>=, 1
    assert ActiveStorage::Blob.exists?(old_orphan.id)
    assert ActiveStorage::Blob.exists?(local_blob.id)

    result = Storage::BlobMaintenanceService.purge_unattached(older_than: 2.days, dry_run: false)
    assert_not ActiveStorage::Blob.exists?(old_orphan.id)
    assert ActiveStorage::Blob.exists?(recent_orphan.id)
    assert ActiveStorage::Blob.exists?(attached.id)
    assert ActiveStorage::Blob.exists?(local_blob.id)
    assert_operator result[:skipped_missing_service], :>=, 1
  end

  test "purge_unattached removes missing-service unattached blobs without raising KeyError when opted in" do
    local_blob = create_missing_service_blob

    result = nil
    assert_nothing_raised do
      result = Storage::BlobMaintenanceService.purge_unattached(
        older_than: 2.days,
        dry_run: false,
        include_missing_services: true
      )
    end

    assert_operator result[:purged_missing_service], :>=, 1
    assert_not ActiveStorage::Blob.exists?(local_blob.id)
  end

  test "purge_unattached never deletes blobs referenced in legacy markdown or Action Text body" do
    article_blob = create_test_blob(created_at: 5.days.ago)
    comment_blob = create_test_blob(created_at: 5.days.ago)
    richtext_blob = create_test_blob(created_at: 5.days.ago)

    article = articles(:published_paid)
    article.update_column(:legacy_markdown_content, "![img](blob://#{article_blob.key}/photo.png)")

    comment = Comment.create!(
      author: users(:reader_one),
      commentable: article,
      content: "<p>hello</p>"
    )
    comment.update_column(:legacy_markdown_content, "![img](blob://#{comment_blob.key}/c.png)")
    comment.content.update!(body: "<p><img src='https://assets.quill.im/#{richtext_blob.key}'></p>")

    audit = Storage::BlobMaintenanceService.audit(older_than: 2.days)
    assert_operator audit[:content_referenced_unattached_count], :>=, 3

    result = Storage::BlobMaintenanceService.purge_unattached(older_than: 2.days, dry_run: false)
    assert_operator result[:skipped_content_referenced], :>=, 3
    assert ActiveStorage::Blob.exists?(article_blob.id)
    assert ActiveStorage::Blob.exists?(comment_blob.id)
    assert ActiveStorage::Blob.exists?(richtext_blob.id)
  end

  test "purge_unattached rescues ActiveRecord::InvalidForeignKey for missing-service blobs" do
    first_blob = create_missing_service_blob
    second_blob = create_missing_service_blob

    original_delete = ActiveStorage::Blob.method(:where)
    raised = false
    ActiveStorage::Blob.define_singleton_method(:where) do |*args|
      if !raised && args.first == { id: first_blob.id }
        raised = true
        raise ActiveRecord::InvalidForeignKey, "fk violation"
      end
      original_delete.call(*args)
    end

    result = Storage::BlobMaintenanceService.purge_unattached(
      older_than: 2.days,
      dry_run: false,
      include_missing_services: true
    )

    assert_equal 1, result[:skipped_attached_race]
    assert ActiveStorage::Blob.exists?(first_blob.id)
    assert_not ActiveStorage::Blob.exists?(second_blob.id)
  ensure
    ActiveStorage::Blob.define_singleton_method(:where, original_delete) if original_delete
  end

  private

  def create_missing_service_blob
    blob = ActiveStorage::Blob.new(
      key: "legacy-local-#{SecureRandom.hex(4)}",
      filename: "legacy.png",
      content_type: "image/png",
      byte_size: 4,
      checksum: Digest::MD5.base64digest("data"),
      service_name: "local",
      created_at: 5.days.ago
    )
    blob.save!(validate: false)
    blob
  end

  def create_test_blob(created_at:)
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("test-data-#{SecureRandom.hex(4)}"),
      filename: "test.png",
      content_type: "image/png"
    )
    blob.update_column(:created_at, created_at)
    blob
  end
end
