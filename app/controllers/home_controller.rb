class HomeController < ApplicationController
  TOP_ARTISTS = 5

  def index
    @query = ThemeQuery.new(catalog, params, metrics: metrics)
    # The same address answers three ways: the page, the gallery frame, and "Load more".
    response.headers["Vary"] = "Turbo-Frame, X-Gallery-Append"
    frame = request.headers["Turbo-Frame"]
    append = request.headers["X-Gallery-Append"]
    return unless set_public_cache(extra_etag: [ Date.current, @query.sort, metrics.generated_at, frame, append, request.query_string ])

    # "Load more" (gallery_controller.js) asks for just the next page's cards and the new footer.
    if append.present?
      return render partial: "home/page", locals: { query: @query }
    end
    return if turbo_frame_request?

    @stats = build_stats
    @top_artists = build_top_artists
  end

  private

  def build_stats
    total = catalog.size
    updated_recently = catalog.themes.count { |t| t.pushed_at && t.pushed_at > 30.days.ago }
    artists = catalog.artist_stats
    prolific = artists.count { |a| a[:count] > 1 }
    dark = catalog.dark.size
    light = catalog.light.size
    pct = ->(n) { total.zero? ? 0 : (n * 100.0 / total).round }

    [
      { label: "Themes published", value: total, icon: :mark,
        detail: "#{updated_recently} updated in the last 30d" },
      { label: "Theme artists", value: artists.size, icon: :github,
        detail: "#{prolific} with more than one theme" },
      { label: "Dark themes", value: dark, icon: :moon, pct: pct.(dark),
        detail: "#{pct.(dark)}% of the catalog" },
      { label: "Light themes", value: light, icon: :sun, pct: pct.(light),
        detail: "#{pct.(light)}% of the catalog" }
    ]
  end

  def build_top_artists
    base = catalog.artist_stats
    return [] if base.empty?

    stats = base.map do |a|
      a.merge(installs: (metrics.any? ? a[:slugs].sum { |s| metrics.total(s) } : 0))
    end

    boards = []
    if metrics.any?
      boards << {
        key: "installs", label: "Installs", href: artists_path(sort: "installs"),
        artists: stats.sort_by { |a| [ -a[:installs], -a[:stars], -a[:count], a[:login].downcase ] }.first(TOP_ARTISTS)
      }
    end
    boards << {
      key: "stars", label: "Stars", href: artists_path(sort: "stars"),
      artists: stats.sort_by { |a| [ -a[:stars], -a[:count], a[:login].downcase ] }.first(TOP_ARTISTS)
    }
    boards << {
      key: "themes", label: "Themes", href: artists_path(sort: "themes"),
      artists: stats.first(TOP_ARTISTS)
    }
    boards
  end
end
