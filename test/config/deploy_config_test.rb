# frozen_string_literal: true

require "test_helper"
require "yaml"

class DeployConfigTest < ActiveSupport::TestCase
  test "deploy.yml does not duplicate the registry server prefix in image" do
    config = YAML.safe_load_file(Rails.root.join("config/deploy.yml"))
    server = config.dig("registry", "server")
    image = config.fetch("image")

    assert_not image.start_with?("#{server}/"),
      "image #{image.inspect} must not duplicate registry.server #{server.inspect}"
    assert_equal "ghcr.io/baizhiheizi/quill", [ server, image ].compact.join("/")
  end
end
