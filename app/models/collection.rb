# A curator's picks for a season or an occasion, from the catalog's `collections`. The home page
# shows it only between `from` and `until` (MM-DD, both days included, every year); its own page
# works all year. `themes` are in the curator's order.
class Collection
  attr_reader :slug, :title, :description, :from, :until, :themes

  def initialize(data, by_slug)
    @slug = data["slug"].to_s.freeze
    @title = data["title"].to_s.freeze
    @description = data["description"].presence&.freeze
    @from = data["from"].to_s.freeze
    @until = data["until"].to_s.freeze
    @themes = Array(data["themes"]).filter_map { |slug| by_slug[slug] }.uniq.freeze
    freeze
  end

  def to_param = slug

  # The title without a closing "collection", for places that already say so: "Winter" under
  # Collections in a breadcrumb.
  def short_title = title.sub(/\s+collection\z/i, "").presence || title
  def size = themes.size

  # A window may run over New Year: 12-01 to 01-05 covers December and the first days of January.
  def active?(date = Date.current)
    day = date.strftime("%m-%d")
    from <= self.until ? day.between?(from, self.until) : (day >= from || day <= self.until)
  end
end
