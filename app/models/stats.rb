# The figures on /stats (and the home page's leaderboard), worked out from the published catalog
# and the install counts. Nothing is stored: growth is read back from the dates in the two feeds,
# so themes and artists that have left the catalog are not in it.
class Stats
  TOP = 5
  # As many as there are color buckets: the two lists sit side by side on /stats.
  TOP_TAGS = ThemeQuery::HUES.size

  # Running totals for consecutive days: `series` is a list of { key:, label:, values: }, with one
  # value per date.
  Growth = Data.define(:dates, :series) do
    # A line needs two points.
    def drawable? = dates.size > 1
  end

  attr_reader :catalog, :metrics

  def initialize(catalog, metrics)
    @catalog = catalog
    @metrics = metrics
  end

  def tiles
    themes = catalog.themes
    artists = catalog.artist_stats
    installs = if metrics.any?
      { label: "Installs", value: metrics.total_installs, icon: :download,
        detail: "#{delimited(metrics.week_installs)} in the last 7 days" }
    end

    [
      { label: "Themes", value: catalog.size, icon: :mark,
        detail: "#{delimited(themes.count { |t| t.added_at && t.added_at > today - 30 })} added in the last 30 days" },
      { label: "Artists", value: artists.size, icon: :github,
        detail: "#{delimited(artists.count { |a| a[:count] > 1 })} with more than one theme" },
      installs,
      { label: "GitHub stars", value: themes.sum(&:stars), icon: :star, detail: "Across all theme repositories" },
      { label: "Dark themes", value: catalog.dark.size, icon: :moon, pct: percent(catalog.dark.size),
        detail: "#{percent(catalog.dark.size)}% of the catalog" },
      { label: "Light themes", value: catalog.light.size, icon: :sun, pct: percent(catalog.light.size),
        detail: "#{percent(catalog.light.size)}% of the catalog" },
      { label: "Wallpapers", value: themes.sum { |t| t.backgrounds["count"].to_i }, icon: :film,
        detail: "#{delimited(themes.count(&:video?))} themes include video" },
      { label: "Recently updated", value: themes.count { |t| t.pushed_at && t.pushed_at > 30.days.ago }, icon: :check,
        detail: "In the last 30 days" }
    ].compact
  end

  # Themes and artists by day: a theme counts from the day it was listed, an artist from the day
  # of their first theme.
  def catalog_growth
    listed = catalog.themes.map(&:added_at)
    first = listed.compact.min or return Growth.new(dates: [], series: [])
    joined = catalog.themes.group_by { |t| t.artist_login.to_s.downcase }.values.map { |ts| ts.filter_map(&:added_at).min }
    dates = (first..[ catalog.generated_at&.to_date, listed.compact.max ].compact.max).to_a

    Growth.new(dates:, series: [
      { key: "themes", label: "Themes", values: running_total(dates, listed.map { |d| d || first }.tally) },
      { key: "artists", label: "Artists", values: running_total(dates, joined.map { |d| d || first }.tally) }
    ])
  end

  def install_growth
    days = metrics.days
    return Growth.new(dates: [], series: []) if days.empty?

    dates = (days.keys.first..[ metrics.generated_at&.to_date, days.keys.last ].compact.max).to_a
    Growth.new(dates:, series: [ { key: "installs", label: "Installs", values: running_total(dates, days) } ])
  end

  # Themes per color bucket, in the gallery's order.
  def hues
    counts = catalog.themes.map(&:hue).tally
    ThemeQuery::HUES.filter_map { |hue| { key: hue, label: Theme::HUE_LABELS.fetch(hue), count: counts[hue] } if counts[hue] }
  end

  def tags
    catalog.themes.flat_map { |t| t.tags.uniq }.tally
      .sort_by { |tag, count| [ -count, tag ] }.first(TOP_TAGS).map { |tag, count| { label: tag, count: } }
  end

  # Ranked lists of themes, as { key:, label:, unit:, icon:, rows: [ [ theme, count ] ] }.
  def top_themes
    boards = [ { key: "stars", label: "Most stars", unit: "GitHub star", icon: :star, count: :stars.to_proc } ]
    if metrics.any?
      boards.unshift(
        { key: "installs", label: "Most installed", unit: "install", icon: :download, count: ->(t) { metrics.total(t.slug) } },
        { key: "trending", label: "Trending this week", unit: "install", icon: :download, count: ->(t) { metrics.week(t.slug) } }
      )
    end
    boards.map do |board|
      themes = ThemeQuery.sort_themes(catalog.themes, board[:key], metrics:).first(TOP)
      board.except(:count).merge(rows: themes.map { |t| [ t, board[:count].call(t) ] })
    end
  end

  def top_artists
    artists = catalog.artist_stats.map { |a| a.merge(installs: a[:slugs].sum { |s| metrics.total(s) }) }
    return [] if artists.empty?

    boards = [
      { key: "stars", label: "Stars", artists: artists.sort_by { |a| [ -a[:stars], -a[:count], a[:login].downcase ] } },
      { key: "themes", label: "Themes", artists: artists }
    ]
    if metrics.any?
      boards.unshift({ key: "installs", label: "Installs",
        artists: artists.sort_by { |a| [ -a[:installs], -a[:stars], -a[:count], a[:login].downcase ] } })
    end
    boards.map { |b| b.merge(artists: b[:artists].first(TOP)) }
  end

  private

  def today = Date.current
  def delimited(number) = ActiveSupport::NumberHelper.number_to_delimited(number)
  def percent(count) = catalog.size.zero? ? 0 : (count * 100.0 / catalog.size).round

  def running_total(dates, per_day)
    sum = 0
    dates.map { |date| sum += per_day.fetch(date, 0) }
  end
end
