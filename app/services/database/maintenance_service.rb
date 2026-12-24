# frozen_string_literal: true

module Database
  class MaintenanceService
    HIGH_CHURN_TABLES = %w[
      impressions
      mixin_network_snapshots
      transfers
      orders
      payments
      noticed_events
      noticed_notifications
      sessions
      active_storage_blobs
      active_storage_attachments
    ].freeze

    INTERNAL_TABLES = %w[schema_migrations ar_internal_metadata].freeze

    def self.schema_tables(schema_path: Rails.root.join("db/schema.rb"))
      content = File.read(schema_path)
      tables = content.scan(/create_table\s+"([^"]+)"/).flatten
      (tables + INTERNAL_TABLES).uniq.sort
    end

    def self.retired_tables(connection: ActiveRecord::Base.connection, schema_path: Rails.root.join("db/schema.rb"))
      expected = schema_tables(schema_path:)
      connection.tables.reject do |table|
        expected.include?(table) || table.start_with?("solid_")
      end.sort
    end

    def self.drop_retired_tables!(dry_run: true, tables: nil, connection: ActiveRecord::Base.connection, schema_path: Rails.root.join("db/schema.rb"))
      retired = retired_tables(connection:, schema_path:)

      targets =
        if tables.present?
          requested = Array(tables).map(&:to_s).uniq
          unsafe = requested - retired
          if unsafe.any?
            raise ArgumentError, "refusing to drop non-retired tables: #{unsafe.join(', ')}"
          end

          requested
        else
          retired
        end

      unless dry_run
        targets.each do |table|
          connection.drop_table(table, if_exists: true)
        end
      end

      { dry_run: dry_run, tables: targets }
    end

    def self.vacuum_analyze_high_churn!(dry_run: false, connection: ActiveRecord::Base.connection)
      targets = HIGH_CHURN_TABLES & connection.tables

      unless dry_run
        if connection.open_transactions.positive?
          raise "VACUUM cannot run inside an open transaction"
        end

        targets.each do |table|
          connection.execute("VACUUM (ANALYZE) #{connection.quote_table_name(table)}")
        end
      end

      { dry_run: dry_run, tables: targets }
    end
  end
end
