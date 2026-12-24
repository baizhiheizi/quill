# frozen_string_literal: true

require "json"

namespace :storage do
  desc "Audit ActiveStorage blobs for missing service references and unattached orphans"
  task audit_blobs: :environment do
    report = Storage::BlobMaintenanceService.audit
    puts JSON.pretty_generate(report)
  end

  desc "Purge unattached ActiveStorage orphan blobs (DRY_RUN=true by default)"
  task purge_orphans: :environment do
    dry_run = ENV.fetch("DRY_RUN", "true") != "false"
    include_missing = ENV.fetch("INCLUDE_MISSING_SERVICES", "false") == "true"
    older_than_days = Integer(ENV.fetch("OLDER_THAN_DAYS", "2"))

    result = Storage::BlobMaintenanceService.purge_unattached(
      older_than: older_than_days.days,
      dry_run: dry_run,
      include_missing_services: include_missing
    )
    puts JSON.pretty_generate(result)
  end
end
