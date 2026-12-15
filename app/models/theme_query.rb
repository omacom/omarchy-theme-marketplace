# Filtering, searching, sorting and paging over the catalog, driven by URL params so
# every gallery state is shareable.
#
# The filters are independent and combine: `mode` (dark/light), `hue` (a color bucket) or `color`
# (any hex, closest first), `featured`, `video` (themes with a video wallpaper), and the search text `q`. Links made before the filters were
# split carried a single `filter=` value (featured/all/dark/light/<hue>); those still work.
class ThemeQuery
  PER_PAGE = 24
  MODES = { "dark" => "Dark", "light" => "Light" }.freeze
  # Spectral order, matching the registry's hue buckets.
  HUES = %w[red orange yellow green teal blue purple pink gray].freeze
  # Everything sortable comes from the catalog itself. Popularity sorts need install counts,
  # which arrive with the Omarchy CLI. The first one is the default.
  SORTS = { "new" => "Newest", "stars" => "Stars", "name" => "Name" }.freeze
  DEFAULT_SORT = SORTS.keys.first

  HUE_SWATCHES = {
    "red" => "#f7768e", "orange" => "#ff9e64", "yellow" => "#e0af68", "green" => "#9ece6a",
    "teal" => "#2ac3de", "blue" => "#7aa2f7", "purple" => "#bb9af7", "pink" => "#f5bde6",
    "gray" => "#9099b2"
  }.freeze

  # A theme matches a color when one of its colors is this close (OKLab); the closest few are
  # shown whatever the distance, so a rare color still finds something.
  COLOR_MATCH = 0.08
  COLOR_MIN_RESULTS = 6

  attr_reader :catalog, :mode, :hue, :query, :sort, :page, :color

  def initialize(catalog, params)
    @catalog = catalog
    @query = params[:q].to_s.strip
    @color = Color.normalize(params[:color])
    legacy = params[:filter].to_s
    @mode = [ params[:mode].to_s, legacy ].find { |v| MODES.key?(v) }
    # A picked color replaces the hue buckets: both answer "which color?".
    @hue = [ params[:hue].to_s, legacy ].find { |v| HUES.include?(v) } unless @color
    # Searching only the featured few hides most of the catalog; a search always covers all of it.
    @featured = (params[:featured].to_s == "1" || legacy == "featured") && @query.blank? && !@color
    @video = params[:video].to_s == "1"
    @sort = SORTS.key?(params[:sort].to_s) ? params[:sort].to_s : DEFAULT_SORT
    @page = [ params[:page].to_i, 1 ].max
  end

  def featured? = @featured
  def video? = @video

  # Whether anything narrows the catalog (sorting does not).
  def filtered? = mode.present? || hue.present? || color.present? || featured? || video? || query.present?

  def results
    @results ||= begin
      themes = narrow(searched, mode:, hue:, video: video?)
      color ? by_color(themes) : sort_themes(themes)
    end
  end

  def total = results.size
  def total_pages = [ (total.to_f / PER_PAGE).ceil, 1 ].max
  def current_page = [ page, total_pages ].min
  def more? = current_page < total_pages

  # Pages add up: page 3 is the first three pages' themes, so a "Load more" address shows
  # everything the person had on screen when they copied it.
  def shown_results = results.first(current_page * PER_PAGE)
  def shown = [ current_page * PER_PAGE, total ].min

  # Only the current page's themes: what "Load more" appends to the ones already on screen.
  def page_results = results.slice((current_page - 1) * PER_PAGE, PER_PAGE) || []

  # How many themes each mode / hue / video chip would show with the other filters as they are.
  # No counts while a color is picked: those results are "the closest", not a fixed set.
  def mode_counts
    @mode_counts ||= color ? {} : narrow(searched, hue:, video: video?).map(&:mode).tally
  end

  def hue_counts
    @hue_counts ||= color ? {} : narrow(searched, mode:, video: video?).map(&:hue).tally
  end

  def video_count
    @video_count ||= (narrow(searched, mode:, hue:).count(&:video?) unless color)
  end

  # URL params for a link that keeps the current state and changes some keys.
  def params_for(**changes)
    base = { mode: mode, hue: hue, featured: ("1" if featured?), video: ("1" if video?), q: query.presence, color: color,
             sort: (sort unless sort == DEFAULT_SORT), page: nil }
    base.merge(changes).compact
  end

  private

  # The themes the search text and the featured switch leave, before mode and hue.
  def searched
    @searched ||= begin
      themes = featured? ? catalog.themes.select(&:featured?) : catalog.themes
      if query.present?
        q = query.downcase
        themes = themes.select do |t|
          t.name.downcase.include?(q) || t.artist_login.to_s.downcase.include?(q) ||
            t.tags.any? { |tag| tag.include?(q) } || t.description.to_s.downcase.include?(q)
        end
      end
      themes
    end
  end

  def narrow(themes, mode: nil, hue: nil, video: false)
    themes = themes.select { |t| t.mode == mode } if mode
    themes = themes.select { |t| t.hue == hue } if hue
    themes = themes.select(&:video?) if video
    themes
  end

  # Closest first; `sort` does not apply while a color is picked.
  def by_color(themes)
    target = Color.oklab(color)
    scored = themes.map { |t| [ t.color_distance(target), t ] }.sort_by(&:first)
    matching = scored.take_while { |distance, _| distance <= COLOR_MATCH }
    matching = scored.first(COLOR_MIN_RESULTS) if matching.size < COLOR_MIN_RESULTS
    matching.map(&:last)
  end

  def sort_themes(themes)
    case sort
    when "stars" then themes.sort_by { |t| [ -t.stars, t.name.downcase ] }
    when "name" then themes.sort_by { |t| t.name.downcase }
    else themes.sort_by { |t| [ -(t.added_at&.jd || 0), t.name.downcase ] }
    end
  end
end
