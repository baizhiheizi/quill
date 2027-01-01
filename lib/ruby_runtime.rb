# frozen_string_literal: true

module RubyRuntime
  VALID_JIT_MODES = %w[yjit zjit none off false].freeze

  module_function

  def jit_mode(env = ENV)
    raw = env["RUBY_JIT"].to_s.strip.downcase
    if raw.empty?
      return "zjit" if defined?(RubyVM::ZJIT) && RubyVM::ZJIT.respond_to?(:enabled?) && RubyVM::ZJIT.enabled?

      "yjit"
    elsif VALID_JIT_MODES.include?(raw)
      raw
    else
      "yjit"
    end
  end

  def parse_max_compile_time_ns(env = ENV)
    raw = env["RUBY_JIT_MAX_COMPILE_TIME_MS"].to_s.strip
    return nil if raw.empty?

    ms = Float(raw, exception: false)
    return nil unless ms&.finite? && ms.positive?

    (ms * 1_000_000).to_i
  end

  def apply_compile_time_budget!(jit_module, env: ENV)
    budget_ns = parse_max_compile_time_ns(env)
    return unless budget_ns
    return unless jit_module.respond_to?(:max_compile_time_ns=)

    jit_module.max_compile_time_ns = budget_ns
  end

  def configure_jit!(config, env: ENV)
    mode = jit_mode(env)

    case mode
    when "zjit"
      config.yjit = false
      config.after_initialize do
        if defined?(RubyVM::ZJIT) && RubyVM::ZJIT.respond_to?(:enable)
          RubyVM::ZJIT.enable unless RubyVM::ZJIT.enabled?
          RubyRuntime.apply_compile_time_budget!(RubyVM::ZJIT, env: env)
        end
      end
    when "none", "off", "false"
      config.yjit = false
    else
      config.yjit = true
      config.after_initialize do
        if defined?(RubyVM::YJIT)
          RubyRuntime.apply_compile_time_budget!(RubyVM::YJIT, env: env)
        end
      end
    end
  end
end
