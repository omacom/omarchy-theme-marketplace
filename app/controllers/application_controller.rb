class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  # Link-preview crawlers are let through: iMessage's says it is Safari 9.
  allow_browser versions: :modern, unless: -> { LinkPreview.crawler?(request.user_agent) }

  helper_method :catalog, :metrics

  rescue_from NotFound do
    suggest_close_matches
    # HTML whatever the path ends in: a slug like "foo.json" would otherwise ask for a JSON template.
    render "errors/not_found", status: :not_found, formats: :html
  end

  private

  def catalog
    @catalog ||= Catalog.current
  end

  def metrics
    @metrics ||= Metrics.current
  end

  def set_public_cache(max_age: 300, swr: 3600, extra_etag: nil)
    etag = [ catalog.generated_at, extra_etag ].compact
    is_stale = stale?(etag: etag, public: true)
    response.headers["Cache-Control"] = "public, max-age=#{max_age}, stale-while-revalidate=#{swr}"
    is_stale
  end

  SUGGESTIONS = 3

  # For a mistyped or renamed theme or artist address: the listed ones spelled most like it.
  def suggest_close_matches
    if (slug = params[:slug].presence)
      @suggested_themes = close_matches(slug, catalog.themes.map(&:slug)).filter_map { |s| catalog.find(s) }
    elsif (login = params[:login].presence)
      @suggested_artists = close_matches(login, catalog.artists)
    end
  rescue StandardError => e
    Rails.logger.warn("[not_found] no suggestions: #{e.class}: #{e.message}")
  end

  # Names containing what was asked for first, then DidYouMean's spelling matches.
  def close_matches(wanted, names)
    wanted = wanted.to_s.downcase.first(100)
    contains = wanted.size >= 3 ? names.select { |n| n.downcase.include?(wanted) || wanted.include?(n.downcase) } : []
    spelled = DidYouMean::SpellChecker.new(dictionary: names).correct(wanted)
    (contains + spelled).uniq.first(SUGGESTIONS)
  end
end
