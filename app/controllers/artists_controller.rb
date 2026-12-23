class ArtistsController < ApplicationController
  SORTS = { "themes" => "Most themes", "stars" => "Most stars", "new" => "Recently active", "name" => "Name" }.freeze
  # Sorts with a meaningful first place show each artist's position.
  RANKED_SORTS = %w[themes stars].freeze
  # The artist's own page lists themes the way the gallery does; same choices, same default.
  THEME_SORTS = ThemeQuery::SORTS

  def index
    @sort = SORTS.key?(params[:sort].to_s) ? params[:sort].to_s : "themes"
    return unless set_public_cache(extra_etag: [ "artists", @sort ])

    @artists = case @sort
    when "stars" then catalog.artist_stats.sort_by { |a| [ -a[:stars], -a[:count], a[:login].downcase ] }
    when "new" then catalog.artist_stats.sort_by { |a| [ -(a[:latest]&.jd || 0), a[:login].downcase ] }
    when "name" then catalog.artist_stats.sort_by { |a| a[:login].downcase }
    else catalog.artist_stats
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

    @sort = THEME_SORTS.key?(params[:sort].to_s) ? params[:sort].to_s : ThemeQuery::DEFAULT_SORT
    return unless set_public_cache(extra_etag: [ "artist", @login, @sort, metrics.generated_at ])

    @themes = ThemeQuery.sort_themes(themes, @sort, metrics: metrics)
    @available_sorts = ThemeQuery.available_sorts(metrics, @sort)
    @stars = themes.sum(&:stars)
    @artist_url = themes.first.artist_url
  end
end
