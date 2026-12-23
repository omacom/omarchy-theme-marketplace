class ArtistsController < ApplicationController
  SORTS = { "trending" => "Trending", "themes" => "Most themes", "installs" => "Most installed", "stars" => "Most stars", "new" => "Recently active", "name" => "Name" }.freeze
  DEFAULT_SORT = "trending"
  FALLBACK_SORT = "themes"
  METRIC_SORTS = %w[trending installs].freeze
  # Sorts with a meaningful first place show each artist's position.
  RANKED_SORTS = %w[themes trending installs stars].freeze
  # The artist's own page lists themes the way the gallery does; same choices, same default.
  THEME_SORTS = ThemeQuery::SORTS

  def index
    default_sort = metrics.any? ? DEFAULT_SORT : FALLBACK_SORT
    @sort = SORTS.key?(params[:sort].to_s) ? params[:sort].to_s : default_sort
    return unless set_public_cache(extra_etag: [ "artists", @sort, metrics.generated_at ])

    @available_sorts = metrics.any? ? SORTS : SORTS.reject { |k, _| METRIC_SORTS.include?(k) && k != @sort }
    stats = catalog.artist_stats.map do |a|
      if metrics.any?
        a.merge(
          installs: a[:slugs].sum { |s| metrics.total(s) },
          week_installs: a[:slugs].sum { |s| metrics.week(s) },
          month_installs: a[:slugs].sum { |s| metrics.month(s) }
        )
      else
        a.merge(installs: 0, week_installs: 0, month_installs: 0)
      end
    end

    @artists = case @sort
    when "trending" then stats.sort_by { |a| [ -a[:week_installs], -a[:month_installs], -a[:stars], -a[:count], a[:login].downcase ] }
    when "installs" then stats.sort_by { |a| [ -a[:installs], -a[:stars], -a[:count], a[:login].downcase ] }
    when "stars" then stats.sort_by { |a| [ -a[:stars], -a[:count], a[:login].downcase ] }
    when "new" then stats.sort_by { |a| [ -(a[:latest]&.jd || 0), a[:login].downcase ] }
    when "name" then stats.sort_by { |a| a[:login].downcase }
    else stats
    end
    @ranked = RANKED_SORTS.include?(@sort)
  end

  def show
    @login = params[:login]
    themes = catalog.by_artist(@login)
    raise NotFound, "No themes by #{@login}" if themes.empty?
    @login = themes.first.artist_login
    # /artists/foo and /artists/FOO are the same page; send both to the catalog's spelling.
    return redirect_to artist_path(@login, sort: params[:sort].presence), status: :moved_permanently if params[:login] != @login

    @sort = THEME_SORTS.key?(params[:sort].to_s) ? params[:sort].to_s : ThemeQuery.default_sort(metrics)
    return unless set_public_cache(extra_etag: [ "artist", Date.current, @login, @sort, metrics.generated_at ])

    @themes = ThemeQuery.sort_themes(themes, @sort, metrics: metrics)
    @available_sorts = ThemeQuery.available_sorts(metrics, @sort)
    @stars = themes.sum(&:stars)
    @installs = themes.sum { |t| metrics.total(t.slug) }
    @artist_url = themes.first.artist_url
  end
end
