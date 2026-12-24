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
