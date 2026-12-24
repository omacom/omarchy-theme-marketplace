require "test_helper"

class StatsTest < ActiveSupport::TestCase
  def catalog(*themes, generated_at: "2026-10-05T12:00:00Z")
    Catalog.new("generated_at" => generated_at, "themes" => themes.map.with_index { |(login, added_at, extra), i|
      { "slug" => "t#{i}", "name" => "T#{i}", "author" => { "login" => login }, "added_at" => added_at }.merge(extra || {})
    })
  end

  test "catalog growth counts themes from their listing and artists from their first theme, every day" do
    growth = Stats.new(catalog([ "a", "2026-10-01" ], [ "A", "2026-10-03" ], [ "b", "2026-10-03" ], [ "c", nil ]), Metrics.empty).catalog_growth

    assert growth.drawable?
    assert_equal (Date.new(2026, 10, 1)..Date.new(2026, 10, 5)).to_a, growth.dates
    themes, artists = growth.series.map { |s| s[:values] }
    assert_equal [ 2, 2, 4, 4, 4 ], themes
    assert_equal [ 2, 2, 3, 3, 3 ], artists
  end

  test "catalog growth of the real catalog ends at its theme and artist counts" do
    real = Catalog.new(Catalog.snapshot)
    themes, artists = Stats.new(real, Metrics.empty).catalog_growth.series.map { |s| s[:values].last }
    assert_equal real.size, themes
    assert_equal real.artists.size, artists
  end

  test "install growth adds up the feed's days, filling the quiet ones" do
    metrics = Metrics.new("generated_at" => "2026-12-26T01:00:00Z",
      "themes" => { "t0" => { "total" => 9, "week" => 9, "month" => 9 } },
      "days" => { "2026-12-25" => 2, "2026-12-23" => 7, "junk" => 5 })
    growth = Stats.new(catalog([ "a", "2026-10-01" ]), metrics).install_growth
    assert_equal Date.new(2026, 12, 23), growth.dates.first
    assert_equal [ 7, 7, 9, 9 ], growth.series.first[:values]
  end

  test "there is nothing to draw without dates or daily counts" do
    stats = Stats.new(catalog([ "a", nil ]), Metrics.new("themes" => { "t0" => { "total" => 3 } }))
    assert_not stats.catalog_growth.drawable?
    assert_not stats.install_growth.drawable?
  end
end
