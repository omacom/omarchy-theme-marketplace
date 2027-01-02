require "socket"
require "test_helper"

class CatalogTest < ActiveSupport::TestCase
  setup { @catalog = Catalog.new(Catalog.snapshot) }

  test "loads the snapshot" do
    assert_operator @catalog.size, :>, 50
    assert_equal 1, @catalog.schema_version
  end

  test "finds a theme by slug and exposes derived fields" do
    theme = @catalog.find("nujabes")
    assert_equal "Nujabes", theme.name
    assert_equal "HalmyLyseas", theme.artist_login
    assert_includes %w[dark light], theme.mode
    assert_match(/\A#[0-9a-f]{6}\z/, theme.accent)
    assert_equal "omarchy theme install nujabes", theme.install
    assert_equal 7, theme.short_commit.length
  end

  # Bulk imports can carry recent added_at dates, so the snapshot itself may hold
  # new themes; what must hold is the rule that decides which ones count. The clock
  # is pinned so the age window and the import cutoff are exercised independently.
  test "recently_added? covers submissions inside the window" do
    travel_to Theme::IMPORT_DATE + 60 do
      assert theme_added(Date.current).recently_added?
      assert theme_added(Date.current - Theme::NEW_FOR_DAYS + 1).recently_added?
      refute theme_added(Date.current - Theme::NEW_FOR_DAYS - 1).recently_added?
      refute Theme.new("slug" => "x").recently_added?
    end
  end

  test "recently_added? never covers the seeded import, however recent" do
    travel_to Theme::IMPORT_DATE + 3 do
      refute theme_added(Theme::IMPORT_DATE).recently_added?
      refute theme_added(Theme::IMPORT_DATE - 1).recently_added?
      assert theme_added(Theme::IMPORT_DATE + 1).recently_added?
    end
  end

  test "only the latest NEW_LIMIT recent themes are new" do
    travel_to Theme::IMPORT_DATE + 60 do
      themes = Array.new(30) { |i| { "slug" => "t#{i}", "name" => format("T%02d", i), "author" => { "login" => "a" }, "added_at" => (Date.current - i / 10).iso8601 } }
      catalog = Catalog.new("themes" => themes.shuffle)
      assert_equal (0...Catalog::NEW_LIMIT).map { |i| "t#{i}" }, catalog.themes.select { |t| catalog.new?(t) }.map(&:slug).sort_by { |s| s[1..].to_i }

      travel Theme::NEW_FOR_DAYS.days
      assert_equal 10, catalog.themes.count { |t| catalog.new?(t) }, "the same catalog ages past the window"
    end
  end

  test "artists are grouped case-insensitively" do
    theme = @catalog.themes.first
    assert_includes @catalog.by_artist(theme.artist_login.upcase), theme
  end

  test "find! raises for unknown slugs" do
    assert_raises(NotFound) { @catalog.find!("nope") }
  end

  private
    def theme_added(date) = Theme.new("slug" => "x", "added_at" => date.iso8601)

  test "similar themes are the closest palettes, never the theme itself" do
    theme = @catalog.find("nujabes")
    similar = @catalog.similar_to(theme)
    assert_equal 3, similar.size
    assert_equal 6, @catalog.similar_to(theme, limit: 6).size
    refute_includes similar, theme
    farthest = similar.map { |t| theme.palette_distance(t) }.max
    others = @catalog.themes - similar - [ theme ]
    assert others.all? { |t| theme.palette_distance(t) >= farthest }
  end

  test "OKLab distance is zero for the same color and grows with difference" do
    assert_in_delta 0, Color.distance(Color.oklab("#7aa2f7"), Color.oklab("#7aa2f7")), 1e-9
    assert_operator Color.distance(Color.oklab("#000000"), Color.oklab("#ffffff")), :>, 0.9
    assert_operator Color.distance(Color.oklab("#7aa2f7"), Color.oklab("#7da6ff")), :<, 0.03
  end

  # The CDN is faked by swapping fetch_remote: it answers with a catalog, :not_modified, or nil
  # when it is unreachable.
  class Loading < ActiveSupport::TestCase
    setup do
      @url = Rails.configuration.x.catalog_url
      @fetch = Catalog.method(:fetch_remote)
      Rails.configuration.x.catalog_url = "https://cdn.test/v1/catalog.json"
      Catalog.reset!
    end

    teardown do
      Rails.configuration.x.catalog_url = @url
      Catalog.define_singleton_method(:fetch_remote, @fetch)
      Catalog.reset!
    end

    def cdn(answer) = Catalog.define_singleton_method(:fetch_remote) { answer }

    def published(generated_at, count: 3)
      data = Catalog.snapshot.merge("generated_at" => generated_at)
      data.merge("themes" => data["themes"].first(count))
    end

    test "every request shares one built catalog until it expires" do
      cdn(published("2026-10-01T00:00:00Z"))
      first = Catalog.current
      cdn(nil)
      assert_same first, Catalog.current
      assert first.themes.frozen?
      assert first.artist_stats.frozen?
    end

    test "an unchanged catalog is not rebuilt" do
      cdn(published("2026-10-01T00:00:00Z"))
      first = Catalog.refresh
      cdn(:not_modified)
      assert_same first, Catalog.refresh
      cdn(published("2026-10-01T00:00:00Z"))
      assert_same first, Catalog.refresh, "same generated_at"
      cdn(published("2026-10-02T00:00:00Z", count: 4))
      assert_equal 4, Catalog.refresh.size
    end

    test "serves the last fetched catalog while the CDN is down" do
      cdn(published("2026-10-01T00:00:00Z"))
      Catalog.refresh
      cdn(nil)
      assert_equal 3, Catalog.refresh.size, "not the older snapshot"
      assert_equal Time.iso8601("2026-10-01T00:00:00Z"), Catalog.current.generated_at
    end

    test "falls back to the snapshot only before anything was fetched" do
      cdn(nil)
      assert_equal Catalog.new(Catalog.snapshot).size, Catalog.current.size
    end

    test "a catalog that does not build falls back to the snapshot on a cold boot" do
      cdn(published("not a date"))
      assert_equal Catalog.new(Catalog.snapshot).size, Catalog.current.size
    end

    test "a catalog that does not build keeps the last one and is downloaded again" do
      cdn(published("2026-10-01T00:00:00Z"))
      Catalog.refresh
      Catalog.instance_variable_set(:@etag, "\"bad\"")
      cdn(published("not a date", count: 4))
      assert_equal 3, Catalog.refresh.size
      assert_nil Catalog.instance_variable_get(:@etag), "next poll must not send If-None-Match"
    end

    test "malformed theme dates do not reject the entire catalog" do
      data = Catalog.snapshot
      data["themes"][0]["pushed_at"] = ""
      data["themes"][0]["added_at"] = "not-a-date"
      data["themes"][0]["archived"] = true
      data["themes"][0]["findings"] = [ { "code" => "BACKGROUND_VIDEO", "path" => "backgrounds/intro.mp4", "message" => "video" } ]
      catalog = Catalog.new(data)
      theme = catalog.themes.first
      assert_nil theme.pushed_at
      assert_nil theme.added_at
      assert theme.archived?
      assert_equal 1, theme.findings.size
    end

    test "fetch_remote rejects non-HTTP URLs and oversized responses" do
      Catalog.define_singleton_method(:fetch_remote, @fetch)
      assert_nil Catalog.fetch_remote("file:///etc/passwd")
      assert_nil Catalog.fetch_remote("http:///missing-host")

      server = TCPServer.new("127.0.0.1", 0)
      port = server.addr[1]
      thread = Thread.new do
        client = server.accept
        loop { break if (line = client.gets).nil? || line == "\r\n" }
        client.write("HTTP/1.1 200 OK\r\nContent-Length: #{Catalog::MAX_BYTES + 1}\r\nConnection: close\r\n\r\n")
        client.close
      rescue IOError, Errno::EPIPE, Errno::ECONNRESET
        nil
      end
      assert_nil Catalog.fetch_remote("http://127.0.0.1:#{port}/catalog.json")
    ensure
      server&.close
      thread&.join(1)
    end
  end
end
