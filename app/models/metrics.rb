require "net/http"

# Aggregated install/trending counts published by the Worker's ThemeMetrics Durable Object
# at /api/metrics.json. Polled in memory using the same lock-free pattern as Catalog.current.
# Fails open to an empty snapshot whenever METRICS_URL is unset or unreachable.
class Metrics
  TTL = 5.minutes
  RETRY_TTL = 1.minute
  MAX_BYTES = 8.megabytes

  Entry = Data.define(:metrics, :expires_at) do
    def fresh? = expires_at > Metrics.clock
  end
  LOCK = Mutex.new

  class << self
    def empty
      @empty ||= new({}).freeze
    end

    def current
      entry = @entry
      return entry.metrics if entry&.fresh?

      if entry
        return entry.metrics unless LOCK.try_lock
        begin
          return @entry.metrics if @entry&.fresh?
          refresh
        ensure
          LOCK.unlock
        end
      else
        LOCK.synchronize { @entry&.metrics || refresh }
      end
    end

    def url
      Rails.configuration.x.metrics_url
    end

    def refresh
      fetched = url.present? ? fetch_remote : nil
      metrics = case fetched
      when :not_modified then @last_fetched
      when Hash then build(fetched)
      end

      if metrics
        @last_fetched = metrics
        keep(metrics, TTL)
      else
        keep(@last_fetched || empty, RETRY_TTL)
      end
    end

    def fetch_remote(target_url = url, redirects: 3)
      uri = URI(target_url)
      return nil unless uri.is_a?(URI::HTTP) && uri.host.present?

      headers = { "Accept" => "application/json", "User-Agent" => "omarchy-themes-site" }
      headers["If-None-Match"] = @etag if @etag && @last_fetched && target_url == @etag_url
      redirect_to = nil
      body = nil
      etag = nil
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 3, read_timeout: 3) do |http|
        http.request_get(uri.request_uri, headers) do |res|
          return :not_modified if res.is_a?(Net::HTTPNotModified)
          if res.is_a?(Net::HTTPRedirection) && res["location"].present? && redirects.positive?
            next_uri = URI.join(uri, res["location"])
            return nil unless next_uri.is_a?(URI::HTTP) && next_uri.host.present?
            return nil if uri.scheme == "https" && next_uri.scheme != "https"

            redirect_to = next_uri.to_s
            break
          end
          return nil unless res.is_a?(Net::HTTPSuccess)

          content_length = res["content-length"]
          return nil if content_length && content_length.to_i > MAX_BYTES

          chunks = String.new(encoding: Encoding::BINARY)
          res.read_body do |chunk|
            chunks << chunk
            return nil if chunks.bytesize > MAX_BYTES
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
      Rails.logger.warn("[metrics] fetch failed: #{e.class}: #{e.message}")
      nil
    end

    def reset!
      @entry = @last_fetched = @etag = @etag_url = nil
    end

    def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    private

    def keep(metrics, ttl)
      @entry = Entry.new(metrics:, expires_at: clock + ttl.to_i)
      metrics
    end

    def build(data)
      new(data).freeze
    rescue StandardError => e
      Rails.logger.warn("[metrics] build failed: #{e.class}: #{e.message}")
      @etag = @etag_url = nil
      nil
    end
  end

  # `days` is the installs of each day that had any ({ Date => count }, oldest first), across all
  # themes ever listed. Empty when the feed has no daily counts.
  attr_reader :generated_at, :days, :total_installs, :week_installs

  def initialize(data)
    data = data.to_h.transform_keys(&:to_s)
    @generated_at = data["generated_at"].present? ? parse_time(data["generated_at"]) : nil
    raw = data["themes"].is_a?(Hash) ? data["themes"] : {}
    @themes = raw.each_with_object({}) do |(slug, counts), out|
      next unless counts.is_a?(Hash)

      out[slug.to_s] = {
        total: counts["total"].to_i,
        week: counts["week"].to_i,
        month: counts["month"].to_i
      }.freeze
    end.freeze
    @total_installs = @themes.sum { |_, c| c[:total] }
    @week_installs = @themes.sum { |_, c| c[:week] }
    @days = parse_days(data["days"]).freeze
    @any = @themes.values.any? { |c| c[:total].positive? }
  end

  def any? = @any
  def total(slug) = @themes.dig(slug.to_s, :total) || 0
  def week(slug) = @themes.dig(slug.to_s, :week) || 0
  def month(slug) = @themes.dig(slug.to_s, :month) || 0

  private

  def parse_days(value)
    return {} unless value.is_a?(Hash)

    value.filter_map { |day, count| (date = parse_date(day)) && [ date, count.to_i ] }.sort_by(&:first).to_h
  end

  def parse_date(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end

  def parse_time(value)
    Time.iso8601(value.to_s)
  rescue ArgumentError
    nil
  end
end
