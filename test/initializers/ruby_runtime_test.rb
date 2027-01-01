# frozen_string_literal: true

require "test_helper"
require_relative "../../lib/ruby_runtime"

class RubyRuntimeTest < ActiveSupport::TestCase
  class FakeConfig
    attr_accessor :yjit
    attr_reader :after_initialize_callbacks

    def initialize
      @after_initialize_callbacks = []
    end

    def after_initialize(&block)
      @after_initialize_callbacks << block
    end
  end

  test "jit_mode defaults to yjit when env is empty and ZJIT is not enabled" do
    assert_equal "yjit", RubyRuntime.jit_mode({})
    assert_equal "yjit", RubyRuntime.jit_mode({ "RUBY_JIT" => "  " })
  end

  test "jit_mode honors valid RUBY_JIT values case-insensitively" do
    assert_equal "zjit", RubyRuntime.jit_mode({ "RUBY_JIT" => "ZJIT" })
    assert_equal "yjit", RubyRuntime.jit_mode({ "RUBY_JIT" => "YJIT" })
    assert_equal "none", RubyRuntime.jit_mode({ "RUBY_JIT" => "none" })
    assert_equal "off", RubyRuntime.jit_mode({ "RUBY_JIT" => "OFF" })
    assert_equal "false", RubyRuntime.jit_mode({ "RUBY_JIT" => "false" })
  end

  test "jit_mode falls back to yjit for unknown values" do
    assert_equal "yjit", RubyRuntime.jit_mode({ "RUBY_JIT" => "unknown" })
  end

  test "jit_mode returns zjit when RubyVM::ZJIT is already enabled and RUBY_JIT is blank" do
    original = RubyVM::ZJIT.method(:enabled?)
    RubyVM::ZJIT.define_singleton_method(:enabled?) { true }

    assert_equal "zjit", RubyRuntime.jit_mode({})
  ensure
    RubyVM::ZJIT.define_singleton_method(:enabled?, original)
  end

  test "parse_max_compile_time_ns converts positive milliseconds to nanoseconds" do
    assert_equal 500_000_000, RubyRuntime.parse_max_compile_time_ns({ "RUBY_JIT_MAX_COMPILE_TIME_MS" => "500" })
    assert_equal 1_500_000, RubyRuntime.parse_max_compile_time_ns({ "RUBY_JIT_MAX_COMPILE_TIME_MS" => "1.5" })
  end

  test "parse_max_compile_time_ns returns nil for unset, blank, zero, negative, or invalid values" do
    assert_nil RubyRuntime.parse_max_compile_time_ns({})
    assert_nil RubyRuntime.parse_max_compile_time_ns({ "RUBY_JIT_MAX_COMPILE_TIME_MS" => "" })
    assert_nil RubyRuntime.parse_max_compile_time_ns({ "RUBY_JIT_MAX_COMPILE_TIME_MS" => "0" })
    assert_nil RubyRuntime.parse_max_compile_time_ns({ "RUBY_JIT_MAX_COMPILE_TIME_MS" => "-10" })
    assert_nil RubyRuntime.parse_max_compile_time_ns({ "RUBY_JIT_MAX_COMPILE_TIME_MS" => "abc" })
    assert_nil RubyRuntime.parse_max_compile_time_ns({ "RUBY_JIT_MAX_COMPILE_TIME_MS" => "Infinity" })
  end

  test "configure_jit! disables yjit and enables zjit after initialize when RUBY_JIT=zjit" do
    config = FakeConfig.new
    enabled_called = false
    budget_set = nil
    orig_enabled = RubyVM::ZJIT.method(:enabled?)
    orig_enable = RubyVM::ZJIT.method(:enable)
    orig_budget = RubyVM::ZJIT.method(:max_compile_time_ns=)

    RubyVM::ZJIT.define_singleton_method(:enabled?) { false }
    RubyVM::ZJIT.define_singleton_method(:enable) { enabled_called = true }
    RubyVM::ZJIT.define_singleton_method(:max_compile_time_ns=) { |ns| budget_set = ns }

    RubyRuntime.configure_jit!(config, env: { "RUBY_JIT" => "zjit", "RUBY_JIT_MAX_COMPILE_TIME_MS" => "250" })

    assert_equal false, config.yjit
    assert_equal 1, config.after_initialize_callbacks.size
    assert_not enabled_called

    config.after_initialize_callbacks.each(&:call)
    assert enabled_called
    assert_equal 250_000_000, budget_set
  ensure
    RubyVM::ZJIT.define_singleton_method(:enabled?, orig_enabled)
    RubyVM::ZJIT.define_singleton_method(:enable, orig_enable)
    RubyVM::ZJIT.define_singleton_method(:max_compile_time_ns=, orig_budget)
  end

  test "configure_jit! leaves yjit enabled and applies compile time budget when RUBY_JIT=yjit" do
    config = FakeConfig.new
    budget_set = nil
    orig_budget = RubyVM::YJIT.method(:max_compile_time_ns=)

    RubyVM::YJIT.define_singleton_method(:max_compile_time_ns=) { |ns| budget_set = ns }

    RubyRuntime.configure_jit!(config, env: { "RUBY_JIT" => "yjit", "RUBY_JIT_MAX_COMPILE_TIME_MS" => "100" })

    assert_equal true, config.yjit
    config.after_initialize_callbacks.each(&:call)
    assert_equal 100_000_000, budget_set
  ensure
    RubyVM::YJIT.define_singleton_method(:max_compile_time_ns=, orig_budget)
  end

  test "configure_jit! disables yjit without callbacks when RUBY_JIT is none, off, or false" do
    %w[none off false].each do |value|
      config = FakeConfig.new
      RubyRuntime.configure_jit!(config, env: { "RUBY_JIT" => value })

      assert_equal false, config.yjit
      assert_empty config.after_initialize_callbacks
    end
  end
end
