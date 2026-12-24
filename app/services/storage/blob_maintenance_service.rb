# frozen_string_literal: true

module Storage
  class BlobMaintenanceService
    def self.configured_service_names
      Rails.configuration.active_storage.service_configurations.keys.map(&:to_s)
    end

    def self.audit(older_than: 2.days)
      configured = configured_service_names
      counts_by_service = ActiveStorage::Blob.group(:service_name).count
      missing = counts_by_service.keys - configured

      missing_scope = missing.any? ? ActiveStorage::Blob.where(service_name: missing) : ActiveStorage::Blob.none

      {
        configured_services: configured,
        counts_by_service: counts_by_service,
        missing_services: missing,
        missing_service_attached_count: missing_scope.joins(:attachments).distinct.count,
        missing_service_unattached_count: missing_scope.unattached.count,
        unattached_orphans_count: ActiveStorage::Blob.unattached.where(created_at: ...older_than.ago).count
      }
    end

    def self.purge_unattached(older_than: 2.days, dry_run: true, include_missing_services: false)
      configured = configured_service_names
      scope = ActiveStorage::Blob.unattached.where(created_at: ...older_than.ago)

      purged_configured = 0
      purged_missing_service = 0
      skipped_missing_service = 0

      scope.find_each do |blob|
        if configured.include?(blob.service_name)
          blob.purge unless dry_run
          purged_configured += 1
        elsif include_missing_services
          unless dry_run
            ActiveStorage::VariantRecord.where(blob_id: blob.id).delete_all
            ActiveStorage::Blob.where(id: blob.id).delete_all
          end
          purged_missing_service += 1
        else
          skipped_missing_service += 1
        end
      end

      {
        dry_run: dry_run,
        purged_configured: purged_configured,
        purged_missing_service: purged_missing_service,
        skipped_missing_service: skipped_missing_service
      }
    end
  end
end
