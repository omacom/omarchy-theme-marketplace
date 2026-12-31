# The share card images named by og:image on theme, artist and collection pages and by /random
# (OgImage draws them), and the pictures to post from /stats (StatsImage).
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

  def random
    themes = catalog.themes
    return head(:not_found) if themes.empty?

    serve(OgImage.random_key(themes)) { |card| card.random_card(themes) }
  end

  # `timeframe` and `lines` are the state of a chart. Only values the charts know reach the key, so
  # made-up ones can't fill the cache.
  def stats
    stats = Stats.new(catalog, Metrics.current)
    name = params[:image]
    return head(:not_found) unless StatsImage.titles(stats).key?(name)

    chart = name.end_with?("-growth")
    timeframe = params[:timeframe] if chart && ChartHelper::TIMEFRAMES.key?(params[:timeframe])
    lines = params[:lines] if chart && %w[10 01].include?(params[:lines])
    serve(StatsImage.key(stats, name, timeframe, lines), image: -> { StatsImage.new(stats) }, type: "image/png") do |card|
      card.draw(name, timeframe:, lines:)
    end
  end

  private

  def catalog = Catalog.current

  def serve(key, image: -> { OgImage.new }, type: "image/jpeg")
    cache_key = "og_image/#{key}"
    entry = Rails.cache.read(cache_key)
    unless entry
      card = image.call
      bytes = yield card
      entry = { bytes: bytes, complete: card.complete? }
      ttl = entry[:complete] ? CACHE_FOR : INCOMPLETE_CACHE_FOR
      Rails.cache.write(cache_key, entry, expires_in: ttl)
    end

    complete = entry[:complete]
    etag = complete ? key : "#{key}-incomplete"
    return unless stale?(etag: etag, public: true)

    expires_in complete ? 1.day : INCOMPLETE_CACHE_FOR, public: true
    send_data entry[:bytes], type: type, disposition: "inline"
  end
end
