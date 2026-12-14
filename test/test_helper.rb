ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "support/og_image_stub"

module ActiveSupport
  class TestCase
    # One process: the share card tests use libvips, which does not survive fork() (it deadlocks on
    # Linux once its threads have started, and macOS kills the child). The suite runs in seconds.
    parallelize(workers: 1)

    setup { OgImageStub.install }

    # There is no database: every test reads the committed catalog snapshot (see config/environments/test.rb).
  end
end
