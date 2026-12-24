# frozen_string_literal: true

require "json"

namespace :db do
  desc "List live database tables that are no longer present in db/schema.rb"
  task audit_retired_tables: :environment do
    tables = Database::MaintenanceService.retired_tables
    puts JSON.pretty_generate(retired_tables: tables)
  end

  desc "Drop retired database tables not in db/schema.rb (requires CONFIRM=1; optional TABLES=a,b)"
  task drop_retired_tables: :environment do
    dry_run = ENV["CONFIRM"] != "1"
    tables = ENV["TABLES"]&.split(",")&.map(&:strip)&.compact_blank

    result = Database::MaintenanceService.drop_retired_tables!(dry_run: dry_run, tables: tables)
    puts JSON.pretty_generate(result)
  end

  desc "Run VACUUM (ANALYZE) on high-churn tables"
  task vacuum_high_churn: :environment do
    dry_run = ENV["DRY_RUN"] == "true"
    result = Database::MaintenanceService.vacuum_analyze_high_churn!(dry_run: dry_run)
    puts JSON.pretty_generate(result)
  end
end
