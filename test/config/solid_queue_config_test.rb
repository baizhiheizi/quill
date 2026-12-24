# frozen_string_literal: true

require "test_helper"
require "erb"
require "yaml"

class SolidQueueConfigTest < ActiveSupport::TestCase
  test "every recurring task queue is consumed by workers in production and development" do
    recurring = load_yaml("config/recurring.yml")
    queue_config = load_yaml("config/queue.yml")

    %w[production development].each do |env|
      worker_queues = queue_config.fetch(env).fetch("workers").flat_map { |w| Array(w["queues"]) }.map(&:to_s)
      next if worker_queues.include?("*")

      recurring.fetch(env).each do |name, task|
        effective_queue = resolve_effective_queue(task)
        assert_includes worker_queues, effective_queue,
          "#{env} recurring task #{name} targets queue #{effective_queue.inspect}, which is not consumed by workers (#{worker_queues.inspect})"
      end
    end
  end

  private

  def load_yaml(relative_path)
    raw = ERB.new(Rails.root.join(relative_path).read).result
    YAML.safe_load(raw, aliases: true)
  end

  def resolve_effective_queue(task)
    return task["queue"].to_s if task["queue"].present?
    return "solid_queue_recurring" if task["command"].present?

    if task["class"].present?
      klass = task["class"].constantize
      return klass.queue_name.to_s if klass.respond_to?(:queue_name) && klass.queue_name.present?
    end

    "default"
  end
end
