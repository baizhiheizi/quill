# frozen_string_literal: true

module Storage
  class PurgeUnattachedBlobsJob < ApplicationJob
    queue_as :low

    def perform
      Storage::BlobMaintenanceService.purge_unattached(
        older_than: 2.days,
        dry_run: false,
        include_missing_services: false
      )
    end
  end
end
