require "net/http"

# The published theme catalog. Fetched from the CDN and kept for a few minutes. When the CDN is
# unreachable the site keeps serving the last catalog it fetched; the snapshot in data/catalog.json
# is only for a process that has never reached the CDN (a cold boot during an outage, and tests).
#
# Every request reads the same built Catalog from process memory: nothing is copied, parsed or
# rebuilt per request, and an unchanged catalog is not downloaded again (the CDN answers 304).
# Catalogs are shared between threads, so they are never changed after they are built.
class Catalog
  TTL = 5.minutes
  # While serving a fallback, try the CDN again this soon.
  RETRY_TTL = 1.minute
  MAX_BYTES = 32.megabytes
  SNAPSHOT = Rails.root.join("data/catalog.json")

  Error = Class.new(StandardError)

  Entry = Data.define(:catalog, :expires_at) do
    def fresh? = expires_at > Catalog.clock
  end
  LOCK = Mutex.new

  class << self
    # When the kept catalog expires, one thread refreshes it and the others keep serving it
    # meanwhile, so no request waits on the CDN except the very first.
    def current
      entry = @entry
      return entry.catalog if entry&.fresh?

      if entry
        return entry.catalog unless LOCK.try_lock
        begin
          return @entry.catalog if @entry&.fresh?
          refresh
        ensure
          LOCK.unlock
        end
      else
        LOCK.synchronize { @entry&.catalog || refresh }
      end
    end

    def url
      Rails.configuration.x.catalog_url
    end

    # The snapshot can be weeks old and still list themes that have since left the catalog, so a
    # fetched copy, however stale, is the better fallback.
    def refresh
      fetched = url.present? ? fetch_remote : nil
      catalog = case fetched
      when :not_modified then @last_fetched
      when Hash then build(fetched)
      end

      if catalog
        @last_fetched = catalog
        keep(catalog, TTL)
      else
        Rails.logger.warn("[catalog] serving the #{@last_fetched ? "last fetched catalog" : "snapshot"}") if url.present?
        keep(@last_fetched || new(snapshot), RETRY_TTL)
      end
    end

    # nil when the fetch failed, :not_modified when the CDN says the catalog is unchanged.
    def fetch_remote(target_url = url, redirects: 3)
      uri = URI(target_url)
      return nil unless uri.is_a?(URI::HTTP) && uri.host.present?

      headers = { "Accept" => "application/json", "User-Agent" => "omarchy-themes-site" }
      headers["If-None-Match"] = @etag if @etag && @last_fetched && target_url == @etag_url
      redirect_to = nil
      body = nil
      etag = nil
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 5, read_timeout: 10) do |http|
        http.request_get(uri.request_uri, headers) do |res|
          return :not_modified if res.is_a?(Net::HTTPNotModified)
          if res.is_a?(Net::HTTPRedirection) && res["location"].present? && redirects.positive?
            next_uri = URI.join(uri, res["location"])
            raise Error, "unsafe redirect target" unless next_uri.is_a?(URI::HTTP) && next_uri.host.present?
            raise Error, "refused HTTPS downgrade redirect" if uri.scheme == "https" && next_uri.scheme != "https"

            redirect_to = next_uri.to_s
            break
          end
          raise Error, "catalog fetch failed: HTTP #{res.code}" unless res.is_a?(Net::HTTPSuccess)

          content_length = res["content-length"]
          raise Error, "catalog response exceeds #{MAX_BYTES} bytes" if content_length && content_length.to_i > MAX_BYTES

          chunks = String.new(encoding: Encoding::BINARY)
          res.read_body do |chunk|
            chunks << chunk
            raise Error, "catalog response exceeds #{MAX_BYTES} bytes" if chunks.bytesize > MAX_BYTES
          end
          body = chunks
          etag = res["ETag"]
        end
      end
      return fetch_remote(redirect_to, redirects: redirects - 1) if redirect_to

      data = JSON.parse(body)
      @etag = etag
      @etag_url = target_url
      data
    rescue StandardError => e
      Rails.logger.warn("[catalog] fetch failed: #{e.class}: #{e.message}")
      nil
    end

    def snapshot
      JSON.parse(File.read(SNAPSHOT))
    end

    # Forget everything kept in memory (tests).
    def reset!
      @entry = @last_fetched = @etag = @etag_url = nil
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    private

    def keep(catalog, ttl)
      @entry = Entry.new(catalog:, expires_at: clock + ttl.to_i)
      catalog
    end

    # A catalog that does not build counts as a failed fetch. Its ETag is forgotten, so the next
    # poll downloads it again instead of being told it is unchanged and never retrying.
    def build(data)
      unchanged?(data) ? @last_fetched : new(data)
    rescue StandardError => e
      Rails.logger.error("[catalog] build failed: #{e.class}: #{e.message}")
      @etag = @etag_url = nil
      nil
    end

    def unchanged?(data)
      @last_fetched&.generated_at.present? && data["generated_at"].present? &&
        @last_fetched.generated_at == Time.iso8601(data["generated_at"])
    end
  end

  FEATURED = "featured"
  # At most this many themes are "new" at once, so a busy week or a bulk import doesn't badge half
  # the gallery.
  NEW_LIMIT = 20
  # Words worth suggesting for a mistyped search; shorter ones match by accident.
  SEARCH_WORD = /[[:alnum:]]{4,}/

  attr_reader :generated_at, :schema_version

  # Everything derived from the themes is worked out here, once per catalog, and frozen: a built
  # catalog is shared by every request until the next one replaces it.
  def initialize(data)
    @schema_version = data["schema_version"]
    @generated_at = data["generated_at"].present? ? Time.iso8601(data["generated_at"]) : nil
    @themes = data.fetch("themes", []).map { |t| Theme.new(t) }.freeze
    @by_slug = @themes.index_by(&:slug).freeze
    @by_artist = @themes.group_by { |t| t.artist_login.to_s.downcase }.transform_values(&:freeze).freeze
    @artists = @themes.map(&:artist_login).uniq.freeze
    @artist_stats = rank_artists.freeze
    @dark = @themes.select(&:dark?).freeze
    @light = @themes.select(&:light?).freeze
    # In the order of the gallery's Newest sort, so the badges are on its first themes.
    @newest_slugs = ThemeQuery.sort_themes(@themes, "new").first(NEW_LIMIT).to_set(&:slug).freeze
    @search_words = @themes.flat_map { |t| t.search_haystack.scan(SEARCH_WORD) }.uniq.freeze
    @collections = build_collections(data.fetch("collections", [])).freeze
    @collections_by_slug = @collections.index_by(&:slug).freeze
  end

  attr_reader :themes, :artists, :artist_stats, :dark, :light, :collections

  def size = @themes.size
  def superthemes? = @themes.any?(&:supertheme?)
  def find(slug) = @by_slug[slug]
  def find!(slug) = find(slug) || raise(NotFound, "No theme #{slug.inspect}")
  # One of the NEW_LIMIT latest themes, and listed recently enough. The date is checked per
  # request: the catalog outlives midnight.
  def new?(theme) = @newest_slugs.include?(theme.slug) && theme.recently_added?
  def by_artist(login) = @by_artist.fetch(login.to_s.downcase, [])
  def find_collection(slug) = @collections_by_slug[slug]
  # The collections that take turns at the top of the home page on `date`, in the curators' order.
  # Asked per request: the catalog outlives midnight.
  def home_collections(date = Date.current) = @collections.select { |c| c.on_home?(date) }

  # The word used by some theme that is spelled most like `word`, or nil.
  def spelled_like(word) = DidYouMean::SpellChecker.new(dictionary: @search_words).correct(word).first

  # The themes whose palettes look most like `theme`'s. Top slugs are cached per catalog generation.
  def similar_to(theme, limit: 3)
    cache_key = [ "similar_to", @generated_at&.to_i, theme.slug, limit ]
    slugs = Rails.cache.fetch(cache_key, expires_in: 1.hour) do
      @themes.reject { |t| t.equal?(theme) }.min_by(limit) { |t| theme.palette_distance(t) }.map(&:slug)
    end
    slugs.filter_map { |s| @by_slug[s] }
  end

  private

  # A catalog from before Featured became a collection only marks its themes `featured`; those
  # are gathered into the collection it would have, so the home page reads one shape.
  def build_collections(listed)
    collections = listed.map { |c| Collection.new(c, @by_slug) }.select { |c| c.slug.present? && c.themes.any? }
    flagged = @themes.select(&:featured?)
    if flagged.any? && collections.none? { |c| c.slug == FEATURED }
      collections.unshift(Collection.new({ "slug" => FEATURED, "title" => "Featured", "home" => true, "themes" => flagged.map(&:slug) }, @by_slug))
    end
    collections
  end

  # One row per artist, ranked by themes published, ties broken by total stars. `latest` is when
  # their newest theme was listed.
  def rank_artists
    @themes.group_by(&:artist_login).map { |login, themes|
      { login: login, url: themes.first.artist_url, count: themes.size, stars: themes.sum(&:stars),
        slugs: themes.map(&:slug).freeze,
        latest: themes.filter_map(&:added_at).max, latest_pushed_at: themes.filter_map(&:pushed_at).max }
    }.sort_by { |a| [ -a[:count], -a[:stars], a[:login].downcase ] }
      .each_with_index.map { |a, i| a.merge(rank: i + 1).freeze }
  end
end
