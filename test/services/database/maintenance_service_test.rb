# frozen_string_literal: true

require "test_helper"

class Database::MaintenanceServiceTest < ActiveSupport::TestCase
  test "schema_tables includes tables declared in db/schema.rb and internal Rails tables" do
    tables = Database::MaintenanceService.schema_tables

    assert_includes tables, "articles"
    assert_includes tables, "users"
    assert_includes tables, "schema_migrations"
    assert_includes tables, "ar_internal_metadata"
  end

  test "retired_tables detects live tables absent from db/schema.rb and excludes schema tables" do
    conn = ActiveRecord::Base.connection
    temp_table = "retired_audit_test_#{SecureRandom.hex(4)}"
    conn.create_table(temp_table) { |t| t.string :name }

    retired = Database::MaintenanceService.retired_tables(connection: conn)
    assert_includes retired, temp_table
    assert_not_includes retired, "articles"
    assert_not_includes retired, "users"
  ensure
    conn.drop_table(temp_table, if_exists: true) if temp_table
  end

  test "drop_retired_tables! refuses non-retired tables and drops retired tables when confirmed" do
    conn = ActiveRecord::Base.connection
    temp_table = "retired_drop_test_#{SecureRandom.hex(4)}"
    conn.create_table(temp_table) { |t| t.string :name }

    assert_raises(ArgumentError) do
      Database::MaintenanceService.drop_retired_tables!(dry_run: false, tables: [ "articles" ], connection: conn)
    end

    dry = Database::MaintenanceService.drop_retired_tables!(dry_run: true, tables: [ temp_table ], connection: conn)
    assert_equal true, dry[:dry_run]
    assert conn.table_exists?(temp_table)

    result = Database::MaintenanceService.drop_retired_tables!(dry_run: false, tables: [ temp_table ], connection: conn)
    assert_equal false, result[:dry_run]
    assert_equal [ temp_table ], result[:tables]
    assert_not conn.table_exists?(temp_table)
  ensure
    conn.drop_table(temp_table, if_exists: true) if temp_table
  end

  test "vacuum_analyze_high_churn! dry_run returns existing high-churn tables" do
    result = Database::MaintenanceService.vacuum_analyze_high_churn!(dry_run: true)

    assert_equal true, result[:dry_run]
    assert_includes result[:tables], "impressions"
    assert_includes result[:tables], "transfers"
    assert_includes result[:tables], "mixin_network_snapshots"
  end
end
