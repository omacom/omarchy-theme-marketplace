# sitemap.xml and robots.txt. Both are rendered rather than static so their URLs use the host the
# site is served on, like the canonical links on every page.
# Inherits from ActionController::Base so allow_browser never turns crawlers away.
class SeoController < ActionController::Base
  helper_method :catalog

  def sitemap
    set_public_cache(max_age: 600, swr: 3600, extra_etag: "sitemap")
  end

  def robots
    return unless set_public_cache(max_age: 3600, swr: 86_400, extra_etag: "robots-2")

    # Search engines stay out of /random, but its share card must be reachable, and so must the page
    # itself for the crawlers that draw link previews.
    previews = LinkPreview::CRAWLERS.map { |name| "User-agent: #{name}\n" }.join
    render plain: "User-agent: *\nAllow: /\nAllow: #{random_og_image_path}\nDisallow: #{random_theme_path}\n\n" \
                  "#{previews}Allow: /\n\nSitemap: #{sitemap_url}\n"
  end

  private

  def catalog
    @catalog ||= Catalog.current
  end

  def set_public_cache(max_age: 300, swr: 3600, extra_etag: nil)
    etag = [ catalog.generated_at, extra_etag ].compact
    is_stale = stale?(etag: etag, public: true)
    response.headers["Cache-Control"] = "public, max-age=#{max_age}, stale-while-revalidate=#{swr}"
    is_stale
  end
end
