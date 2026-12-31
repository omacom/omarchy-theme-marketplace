# A curator's picks, from the catalog's `collections`; `themes` are in the curator's order, and
# pages show them `shuffled` so each gets its time up front. With
# `from` and `until` (MM-DD, both days included, every year) it is seasonal and takes its turn on
# the home page only between them. Without them it is permanent, and is on the home page when the
# curators set `home`. Its own page works all year either way. `curator` is the GitHub login of
# whoever put it together, when the catalog names one.
class Collection
  # How long an order lasts: as long as browsers keep a page (ApplicationController#set_public_cache).
  SHUFFLE_EVERY = 5.minutes

  # Which order it is time for. Part of the ETag of every page that shows one, or a page kept by a
  # browser or a proxy would be confirmed as current and never change.
  def self.shuffle_turn(now = Time.current) = now.to_i / SHUFFLE_EVERY.to_i

  attr_reader :slug, :title, :description, :curator, :from, :until, :themes

  def initialize(data, by_slug)
    @slug = data["slug"].to_s.freeze
    @title = data["title"].to_s.freeze
    @description = data["description"].presence&.freeze
    @curator = data["curator"].presence&.freeze
    @from = data["from"].presence&.freeze
    @until = data["until"].presence&.freeze
    @home = data["home"] == true
    @themes = Array(data["themes"]).filter_map { |slug| by_slug[slug] }.uniq.freeze
    freeze
  end

  def to_param = slug

  # The title without a closing "collection", for places that already say so: "Winter" under
  # Collections in a breadcrumb.
  def short_title = title.sub(/\s+collection\z/i, "").presence || title
  def size = themes.size

  # The themes in a random order that changes every SHUFFLE_EVERY. Seeded by the time rather than
  # drawn per request, so every page and every server process shows the same order meanwhile.
  def shuffled(now = Time.current)
    themes.shuffle(random: Random.new(Zlib.crc32("#{slug}/#{self.class.shuffle_turn(now)}")))
  end

  def seasonal? = from.present? && self.until.present?

  # A window may run over New Year: 12-01 to 01-05 covers December and the first days of January.
  def in_season?(date = Date.current)
    return false unless seasonal?
    day = date.strftime("%m-%d")
    from <= self.until ? day.between?(from, self.until) : (day >= from || day <= self.until)
  end

  # Whether it takes a turn at the top of the home page on `date`.
  def on_home?(date = Date.current) = seasonal? ? in_season?(date) : @home
end
