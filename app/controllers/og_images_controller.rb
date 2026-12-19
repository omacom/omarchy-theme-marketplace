# The share card images named by og:image on theme, artist and collection pages (OgImage draws them).
#
# Not an ApplicationController: link-preview crawlers don't send a modern browser's user agent, and
# allow_browser would turn them away. A card is drawn once per catalog change, then served from
# Rails.cache; browsers and crawlers may keep it for a day. A card drawn without its screenshot or
# avatar (the CDN or GitHub didn't answer) is cached only briefly, so the next request tries again.
class OgImagesController < ActionController::Base
  CACHE_FOR = 1.week
  INCOMPLETE_CACHE_FOR = 5.minutes

  def theme
    theme = catalog.find(params[:slug]) or return head(:not_found)
    serve(OgImage.theme_key(theme)) { |card| card.theme_card(theme) }
  end

  def artist
    themes = catalog.by_artist(params[:login])
    return head(:not_found) if themes.empty?

    login = themes.first.artist_login
    serve(OgImage.artist_key(login, themes)) { |card| card.artist_card(login, themes) }
  end

  def collection
    collection = catalog.find_collection(params[:slug]) or return head(:not_found)
    serve(OgImage.collection_key(collection)) { |card| card.collection_card(collection) }
  end

  private

  def catalog = Catalog.current

  def serve(key)
    return unless stale?(etag: key, public: true)

    cache_key = "og_image/#{key}"
    jpeg = Rails.cache.read(cache_key)
    unless jpeg
      card = OgImage.new
      jpeg = yield card
      Rails.cache.write(cache_key, jpeg, expires_in: card.complete? ? CACHE_FOR : INCOMPLETE_CACHE_FOR)
    end
    expires_in 1.day, public: true
    send_data jpeg, type: "image/jpeg", disposition: "inline"
  end
end
