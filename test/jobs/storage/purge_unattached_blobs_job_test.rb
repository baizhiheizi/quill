# frozen_string_literal: true

require "test_helper"

class Storage::PurgeUnattachedBlobsJobTest < ActiveSupport::TestCase
  test "enqueues on low queue and invokes BlobMaintenanceService" do
    assert_equal "low", Storage::PurgeUnattachedBlobsJob.new.queue_name

    called_with = nil
    original = Storage::BlobMaintenanceService.method(:purge_unattached)
    Storage::BlobMaintenanceService.define_singleton_method(:purge_unattached) do |**kwargs|
      called_with = kwargs
      { dry_run: false, purged_configured: 0, purged_missing_service: 0, skipped_missing_service: 0 }
    end

    Storage::PurgeUnattachedBlobsJob.perform_now

    assert_equal({ older_than: 2.days, dry_run: false, include_missing_services: false }, called_with)
  ensure
    Storage::BlobMaintenanceService.define_singleton_method(:purge_unattached, original)
  end
end
