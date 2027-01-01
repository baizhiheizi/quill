# frozen_string_literal: true

require_relative "../../lib/ruby_runtime"

# Eagerly load lazy Ruby 4.1 error-display gems and compact the heap before
# Solid Queue forks worker/dispatcher processes so they stay in COW memory.
if defined?(SolidQueue) && !Rails.env.test?
  SolidQueue.on_start do
    Process.warmup if Process.respond_to?(:warmup)
  end
end
