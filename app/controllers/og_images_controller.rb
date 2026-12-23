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
    cache_key = "og_image/#{key}"
    entry = Rails.cache.read(cache_key)
    unless entry
      card = OgImage.new
      jpeg = yield card
      entry = { jpeg: jpeg, complete: card.complete? }
      ttl = entry[:complete] ? CACHE_FOR : INCOMPLETE_CACHE_FOR
      Rails.cache.write(cache_key, entry, expires_in: ttl)
    end

    complete = entry[:complete]
    etag = complete ? key : "#{key}-incomplete"
    return unless stale?(etag: etag, public: true)

    expires_in complete ? 1.day : INCOMPLETE_CACHE_FOR, public: true
    send_data entry[:jpeg], type: "image/jpeg", disposition: "inline"
  end
end
