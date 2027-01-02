require "socket"
require "test_helper"

class MetricsTest < ActiveSupport::TestCase
  setup { Metrics.reset! }
  teardown { Metrics.reset! }

  test "empty snapshot reports zero counts and any? false" do
    m = Metrics.empty
    assert_not m.any?
    assert_equal 0, m.total("nujabes")
    assert_equal 0, m.week("nujabes")
    assert_equal 0, m.month("nujabes")
  end

  test "parses generated_at and per-theme total/week/month counts" do
    m = Metrics.new(
      "generated_at" => "2026-12-22T18:00:00Z",
      "themes" => {
        "nujabes" => { "total" => 42, "week" => 7, "month" => 19 },
        "bad" => "ignored"
      }
    )
    assert m.any?
    assert_equal Time.iso8601("2026-12-22T18:00:00Z"), m.generated_at
    assert_equal 42, m.total("nujabes")
    assert_equal 7, m.week("nujabes")
    assert_equal 19, m.month("nujabes")
    assert_equal 0, m.total("unknown")
  end

  test "tolerates malformed generated_at" do
    m = Metrics.new("generated_at" => "not-a-date", "themes" => {})
    assert_nil m.generated_at
    assert_not m.any?
  end

  test "refresh uses ETag 304 and falls back to last fetched when fetch fails" do
    original_url = Rails.configuration.x.metrics_url
    original_fetch = Metrics.method(:fetch_remote)
    Rails.configuration.x.metrics_url = "https://themes.omarchy.org/api/metrics.json"

    Metrics.define_singleton_method(:fetch_remote) do
      { "generated_at" => "2026-12-22T18:00:00Z", "themes" => { "nujabes" => { "total" => 5, "week" => 2, "month" => 5 } } }
    end
    assert_equal 5, Metrics.refresh.total("nujabes")

    Metrics.define_singleton_method(:fetch_remote) { :not_modified }
    assert_equal 5, Metrics.refresh.total("nujabes")

    Metrics.define_singleton_method(:fetch_remote) { nil }
    assert_equal 5, Metrics.refresh.total("nujabes")
  ensure
    Rails.configuration.x.metrics_url = original_url
    Metrics.define_singleton_method(:fetch_remote, original_fetch)
  end

  test "fetch_remote rejects non-HTTP URLs and oversized responses" do
    assert_nil Metrics.fetch_remote("file:///etc/passwd")
    assert_nil Metrics.fetch_remote("http:///missing-host")

    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    thread = Thread.new do
      client = server.accept
      loop { break if (line = client.gets).nil? || line == "\r\n" }
      client.write("HTTP/1.1 200 OK\r\nContent-Length: #{Metrics::MAX_BYTES + 1}\r\nConnection: close\r\n\r\n")
      client.close
    rescue IOError, Errno::EPIPE, Errno::ECONNRESET
      nil
    end
    assert_nil Metrics.fetch_remote("http://127.0.0.1:#{port}/metrics.json")
  ensure
    server&.close
    thread&.join(1)
  end
end
