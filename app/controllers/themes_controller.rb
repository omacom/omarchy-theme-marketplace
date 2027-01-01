class ThemesController < ApplicationController
  # "Surprise me": a different theme each time, so the answer must never be cached or prefetched.
  # Link-preview crawlers get a page whose share card says what the link does.
  def random
    theme = catalog.themes.sample or raise NotFound, "The catalog is empty"
    response.headers["Cache-Control"] = "no-store"
    return render(formats: :html) if LinkPreview.crawler?(request.user_agent)

    redirect_to theme_path(theme), status: :see_other
  end

  def show
    @theme = catalog.find!(params[:slug])
    return unless set_public_cache(extra_etag: [ "theme", Date.current, @theme.slug, @theme.commit, metrics.generated_at ])

    @more_by_artist = catalog.by_artist(@theme.artist_login).reject { |t| t.slug == @theme.slug }.first(3)
    @similar = catalog.similar_to(@theme, limit: 9) # three views of the carousel
  end
end
