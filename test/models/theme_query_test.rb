require "test_helper"

class ThemeQueryTest < ActiveSupport::TestCase
  setup { @catalog = Catalog.new(Catalog.snapshot) }

  def query(**params)
    ThemeQuery.new(@catalog, ActionController::Parameters.new(params))
  end

  test "shows the whole catalog, newest first, by default" do
    q = query
    assert_not q.filtered?
    assert_equal @catalog.size, q.total
    added = q.results.map { |t| t.added_at&.jd || 0 }
    assert_equal added.sort.reverse, added
  end

  test "mode and hue combine" do
    assert query(mode: "dark").results.all?(&:dark?)
    assert query(hue: "blue").results.all? { |t| t.hue == "blue" }
    both = query(mode: "light", hue: "blue")
    assert both.total.positive?
    assert both.results.all? { |t| t.light? && t.hue == "blue" }
  end

  test "video keeps themes with a video wallpaper and combines with the other filters" do
    videos = @catalog.themes.select(&:video?)
    assert videos.any?
    q = query(video: "1")
    assert q.filtered?
    assert_equal videos.size, q.total
    assert_equal videos.size, query.video_count
    assert q.results.all?(&:video?)
    assert_equal({ video: "1" }, q.params_for)
    dark = query(video: "1", mode: "dark")
    assert dark.results.all? { |t| t.video? && t.dark? }
    assert_equal dark.total, query(mode: "dark").video_count
    assert_equal dark.total, q.mode_counts["dark"]
    assert_not query(video: "yes").video?
  end

  test "super keeps superthemes, and a theme with both modes counts under each" do
    theme = ->(slug, **more) { { "slug" => slug, "name" => slug, "mode" => "dark", "hue" => "blue", "author" => { "login" => "a" } }.merge(more.transform_keys(&:to_s)) }
    catalog = Catalog.new("themes" => [
      theme.("both", modes: %w[light dark], mode: "light", supertheme: true),
      theme.("super", supertheme: true, backgrounds: { "has_video" => true }),
      theme.("plain", supertheme: false), theme.("old")
    ])
    run = ->(**params) { ThemeQuery.new(catalog, params.merge(sort: "name")) }
    slugs = ->(**params) { run.(**params).results.map(&:slug) }

    assert_equal %w[both super], slugs.(super: "1")
    assert_equal %w[both], slugs.(super: "1", mode: "light")
    assert_equal %w[both old plain super], slugs.(mode: "dark")
    assert_equal %w[super], slugs.(super: "1", video: "1")
    assert_equal %w[both super], slugs.(q: "supertheme")
    assert_equal %w[both super], slugs.(super: "1", color: "#ff0000").sort

    q = run.(super: "1")
    assert q.filtered?
    assert_equal "1", q.params_for[:super]
    assert_equal({ "light" => 1, "dark" => 2 }, q.mode_counts)
    assert_equal({ "blue" => 2 }, q.hue_counts)
    assert_equal 1, q.video_count
    assert_equal 2, run.().supertheme_count
    assert_equal 1, run.(video: "1").supertheme_count
    assert_equal 1, run.(mode: "light").supertheme_count
    assert catalog.superthemes?
    assert_not @catalog.superthemes?
  end

  test "links from before the filters were split still work" do
    assert_equal "dark", query(filter: "dark").mode
    assert_equal "blue", query(filter: "blue").hue
    assert_not query(filter: "all").filtered?
    assert_equal({ mode: "light" }, query(filter: "light").params_for)
  end

  test "ignores unknown filters" do
    q = query(filter: "<script>", mode: "sepia", hue: "beige")
    assert_not q.filtered?
    assert_equal @catalog.size, q.total
  end

  test "searches name and artist" do
    assert query(q: "nuja").results.map(&:slug).include?("nujabes")
    assert query(q: "halmy").results.map(&:slug).include?("nujabes")
    assert_empty query(q: "zzzzzzzz").results
  end

  test "a search matches every word, in any order, and mode and color too" do
    theme = @catalog.find("nujabes")
    [ "nujabes halmy", "halmy nujabes", "halmy-nujabes", "#{theme.mode} nujabes", "nujabes #{theme.hue}" ].each do |q|
      assert_includes query(q:).results, theme, q
    end
    assert_empty query(q: "nujabes zzzzzzzz").results
    assert query(q: "-").results
  end

  test "a search puts name matches first, whatever the sort" do
    theme = ->(slug, name, stars, tags = []) { { "slug" => slug, "name" => name, "stars" => stars, "tags" => tags, "author" => { "login" => "a" } } }
    catalog = Catalog.new("themes" => [
      theme.("tagged", "Zebra", 900, %w[neon night]), theme.("part", "Neon", 500, %w[night]),
      theme.("both", "Neon Night City", 5), theme.("both2", "Night of Neon", 50), theme.("exact", "Neon Night", 0)
    ])
    slugs = ->(sort) { ThemeQuery.new(catalog, { q: "neon night", sort: }).results.map(&:slug) }
    assert_equal %w[exact both2 both part tagged], slugs.("stars")
    assert_equal %w[exact both both2 part tagged], slugs.("name")
  end

  test "suggests a spelling only when a search finds nothing and the respelling does" do
    assert_equal "nujabes", query(q: "nujabse").suggestion
    assert_equal "dark nujabes", query(q: "dark nujabse").suggestion
    assert_nil query(q: "nujabes").suggestion
    assert_nil query(q: "zzzzzzzz").suggestion
    assert_nil query.suggestion
    other = @catalog.find("nujabes").dark? ? "light" : "dark"
    assert_nil query(q: "nujabse", mode: other).suggestion, "nothing to find under this filter"
  end

  test "a search keeps mode and hue" do
    assert_includes query(q: "nuja").results.map(&:slug), "nujabes"
    assert_equal "dark", query(mode: "dark", q: "nuja").mode
  end

  test "the featured filter is gone: its old links show everything" do
    assert_not query(featured: "1").filtered?
    assert_not query(filter: "featured").filtered?
  end

  test "counts what each mode and hue chip would show" do
    q = query(mode: "light")
    assert_equal @catalog.light.size, q.mode_counts["light"]
    assert_equal @catalog.dark.size, q.mode_counts["dark"], "mode counts ignore the mode itself"
    assert_equal @catalog.light.count { |t| t.hue == "blue" }, q.hue_counts["blue"]
    assert_equal q.total, q.hue_counts.values.sum
    assert_empty query(color: "#ff69b4").hue_counts
  end

  test "sorts" do
    names = query(sort: "name").results.map { |t| t.name.downcase }
    assert_equal names.sort, names
    stars = query(sort: "stars").results.map(&:stars)
    assert_equal stars.sort.reverse, stars
  end

  test "pages add up, 24 at a time, and the page is clamped" do
    q = query(page: 2)
    assert q.more?
    assert_equal 48, q.shown_results.size
    assert_equal 48, q.shown
    assert_equal q.results[24, 24], q.page_results
    last = query(page: 999)
    assert_equal last.total_pages, last.current_page
    assert_not last.more?
    assert_equal last.total, last.shown
  end

  test "params_for drops defaults" do
    q = query(mode: "dark", hue: "blue", q: "x", sort: "stars", page: 3)
    assert_equal({ mode: "dark", hue: "blue", q: "x", sort: "stars" }, q.params_for)
    assert_equal({ mode: "dark", q: "x", sort: "stars", page: 2 }, q.params_for(hue: nil, page: 2))
    assert_empty query(sort: "new").params_for
  end

  test "searches descriptions" do
    theme = @catalog.themes.find { |t| t.description.to_s.split.any? { |w| w.size > 6 } }
    word = theme.description.split.find { |w| w.size > 6 }.downcase.delete("^a-z")
    assert_includes query(q: word).results, theme
  end

  test "finds themes by color, closest first" do
    theme = @catalog.find("nujabes")
    results = query(color: theme.accent).results
    assert_equal theme, results.first, "its own accent is the closest match"
    target = Color.oklab(theme.accent)
    distances = results.map { |t| t.color_distance(target) }
    assert_equal distances.sort, distances
  end

  test "a color search replaces the hue and keeps the mode" do
    q = query(hue: "blue", color: "#ff69b4")
    assert_nil q.hue
    assert query(mode: "light", color: "#ff69b4").results.all?(&:light?)
    assert_equal "#ff69b4", q.params_for[:color]
  end

  test "a rare color still finds the closest few" do
    assert_operator query(color: "#00ff00").total, :>=, ThemeQuery::COLOR_MIN_RESULTS
  end

  test "ignores a malformed color" do
    assert_nil query(color: "red; drop").color
    assert_nil query(color: "#12345").color
    assert_equal "#abcdef", query(color: "ABCDEF").color
  end

  test "detects #rrggbb and #rgb hex typed in the main search box" do
    theme = @catalog.find("nujabes")
    q = query(q: theme.accent)
    assert q.color_from_query?
    assert_equal theme.accent.downcase, q.color
    assert_equal theme, q.results.first

    short = query(q: "#0f0")
    assert short.color_from_query?
    assert_equal "#00ff00", short.color
    assert_operator short.total, :>=, ThemeQuery::COLOR_MIN_RESULTS

    word = query(q: "red")
    assert_not word.color_from_query?
    assert_nil word.color

    assert_not q.color_fallback?, "a real close match should not report fallback"
    assert_not short.params_for(color: nil).key?(:q), "clearing inferred color drops q"
    assert_not short.params_for(hue: "blue", color: nil).key?(:q), "replacing inferred color with hue drops q"
  end

  test "sorts by trending and installs when metrics are available, hiding them otherwise" do
    assert_not_includes query.available_sorts.keys, "trending"
    assert_not_includes query.available_sorts.keys, "installs"

    themes = @catalog.themes.first(3)
    a, b, c = themes.map(&:slug)
    metrics = Metrics.new(
      "generated_at" => "2026-12-22T18:00:00Z",
      "themes" => {
        a => { "total" => 10, "week" => 1, "month" => 2 },
        b => { "total" => 50, "week" => 2, "month" => 10 },
        c => { "total" => 20, "week" => 9, "month" => 12 }
      }
    )

    q_default = ThemeQuery.new(@catalog, ActionController::Parameters.new({}), metrics: metrics)
    assert_equal "trending", q_default.sort
    assert_equal [ c, b, a ], q_default.results.first(3).map(&:slug)
    assert_not q_default.params_for.key?(:sort)
    assert_equal "new", ThemeQuery.new(@catalog, ActionController::Parameters.new(sort: "new"), metrics: metrics).params_for[:sort]

    q_trend = ThemeQuery.new(@catalog, ActionController::Parameters.new(sort: "trending"), metrics: metrics)
    assert_includes q_trend.available_sorts.keys, "trending"
    assert_includes q_trend.available_sorts.keys, "installs"
    assert_equal [ c, b, a ], q_trend.results.first(3).map(&:slug)

    q_installs = ThemeQuery.new(@catalog, ActionController::Parameters.new(sort: "installs"), metrics: metrics)
    assert_equal [ b, c, a ], q_installs.results.first(3).map(&:slug)
  end
end
