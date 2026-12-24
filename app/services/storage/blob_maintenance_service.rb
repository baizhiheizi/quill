# frozen_string_literal: true

module Storage
  class BlobMaintenanceService
    def self.configured_service_names
      Rails.configuration.active_storage.service_configurations.keys.map(&:to_s)
    end

    def self.content_referenced?(blob_key)
      return false if blob_key.blank?

      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(blob_key)}%"

      Article.where.not(legacy_markdown_content: [ nil, "" ])
             .where("legacy_markdown_content LIKE ?", pattern)
             .exists? ||
        Comment.where.not(legacy_markdown_content: [ nil, "" ])
               .where("legacy_markdown_content LIKE ?", pattern)
               .exists? ||
        ActionText::RichText.where("body LIKE ?", pattern).exists?
    end

    def self.audit(older_than: 2.days)
      configured = configured_service_names
      counts_by_service = ActiveStorage::Blob.group(:service_name).count
      missing = counts_by_service.keys - configured

      missing_scope = missing.any? ? ActiveStorage::Blob.where(service_name: missing) : ActiveStorage::Blob.none
      orphan_scope = ActiveStorage::Blob.unattached.where(created_at: ...older_than.ago)

      content_referenced_unattached_count = 0
      orphan_scope.find_each do |blob|
        content_referenced_unattached_count += 1 if content_referenced?(blob.key)
      end

      {
        configured_services: configured,
        counts_by_service: counts_by_service,
        missing_services: missing,
        missing_service_attached_count: missing_scope.joins(:attachments).distinct.count,
        missing_service_unattached_count: missing_scope.unattached.count,
        unattached_orphans_count: orphan_scope.count,
        content_referenced_unattached_count: content_referenced_unattached_count
      }
    end

    def self.purge_unattached(older_than: 2.days, dry_run: true, include_missing_services: false)
      configured = configured_service_names
      scope = ActiveStorage::Blob.unattached.where(created_at: ...older_than.ago)

      purged_configured = 0
      purged_missing_service = 0
      skipped_missing_service = 0
      skipped_content_referenced = 0
      skipped_attached_race = 0

      scope.find_each do |blob|
        if content_referenced?(blob.key)
          skipped_content_referenced += 1
          next
        end

        if configured.include?(blob.service_name)
          blob.purge unless dry_run
          purged_configured += 1
        elsif include_missing_services
          if purge_missing_service_blob(blob, dry_run:)
            purged_missing_service += 1
          else
            skipped_attached_race += 1
          end
        else
          skipped_missing_service += 1
        end
      end

      {
        dry_run: dry_run,
        purged_configured: purged_configured,
        purged_missing_service: purged_missing_service,
        skipped_missing_service: skipped_missing_service,
        skipped_content_referenced: skipped_content_referenced,
        skipped_attached_race: skipped_attached_race
      }
    end

    def self.purge_missing_service_blob(blob, dry_run:)
      return true if dry_run

      ActiveRecord::Base.transaction do
        return false if ActiveStorage::Attachment.where(blob_id: blob.id).exists?

        ActiveStorage::VariantRecord.where(blob_id: blob.id).delete_all
        ActiveStorage::Blob.where(id: blob.id).delete_all
      end
      true
    rescue ActiveRecord::InvalidForeignKey
      false
    end
    private_class_method :purge_missing_service_blob
  end
end
