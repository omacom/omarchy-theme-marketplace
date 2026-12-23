# Filtering, searching, sorting and paging over the catalog, driven by URL params so
# every gallery state is shareable.
#
# The filters are independent and combine: `mode` (dark/light), `hue` (a color bucket) or `color`
# (any hex, closest first), `video` (themes with a video wallpaper), and the search text `q`. Links made before the filters were
# split carried a single `filter=` value (all/dark/light/<hue>); those still work.
class ThemeQuery
  PER_PAGE = 24
  MODES = { "dark" => "Dark", "light" => "Light" }.freeze
  # Spectral order, matching the registry's hue buckets.
  HUES = %w[red orange yellow green teal blue purple pink gray].freeze
  # Everything sortable comes from the catalog and install metrics. The first one is the default.
  SORTS = { "trending" => "Trending", "new" => "Newest", "installs" => "Most installed", "stars" => "Stars", "name" => "Name" }.freeze
  DEFAULT_SORT = "trending"
  FALLBACK_SORT = "new"
  METRIC_SORTS = %w[trending installs].freeze

  def self.default_sort(metrics) = metrics.any? ? DEFAULT_SORT : FALLBACK_SORT

  HUE_SWATCHES = {
    "red" => "#f7768e", "orange" => "#ff9e64", "yellow" => "#e0af68", "green" => "#9ece6a",
    "teal" => "#2ac3de", "blue" => "#7aa2f7", "purple" => "#bb9af7", "pink" => "#f5bde6",
    "gray" => "#9099b2"
  }.freeze

  # A theme matches a color when one of its colors is this close (OKLab); the closest few are
  # shown whatever the distance, so a rare color still finds something.
  COLOR_MATCH = 0.08
  COLOR_MIN_RESULTS = 6

  attr_reader :catalog, :metrics, :mode, :hue, :query, :sort, :page, :color

  def self.sort_themes(themes, sort, metrics: Metrics.empty)
    case sort
    when "trending" then themes.sort_by { |t| [ -metrics.week(t.slug), -metrics.month(t.slug), -t.stars, t.name_downcase ] }
    when "installs" then themes.sort_by { |t| [ -metrics.total(t.slug), -t.stars, t.name_downcase ] }
    when "stars" then themes.sort_by { |t| [ -t.stars, t.name_downcase ] }
    when "name" then themes.sort_by(&:name_downcase)
    else themes.sort_by { |t| [ -(t.added_at&.jd || 0), t.name_downcase ] }
    end
  end

  def self.available_sorts(metrics, current_sort = nil)
    return SORTS if metrics.any?

    SORTS.reject { |k, _| METRIC_SORTS.include?(k) && k != current_sort }
  end

  def initialize(catalog, params, metrics: Metrics.empty)
    @catalog = catalog
    @metrics = metrics
    @query = params[:q].to_s.strip
    @color = Color.normalize(params[:color])
    @color_from_query = false
    if @color.nil? && (hex = Color.parse_search_hex(@query))
      @color = hex
      @color_from_query = true
    end
    @color_fallback = false
    legacy = params[:filter].to_s
    @mode = [ params[:mode].to_s, legacy ].find { |v| MODES.key?(v) }
    # A picked color replaces the hue buckets: both answer "which color?".
    @hue = [ params[:hue].to_s, legacy ].find { |v| HUES.include?(v) } unless @color
    @video = params[:video].to_s == "1"
    @default_sort = self.class.default_sort(@metrics)
    @sort = SORTS.key?(params[:sort].to_s) ? params[:sort].to_s : @default_sort
    @page = [ params[:page].to_i, 1 ].max
  end

  def video? = @video
  def color_from_query? = @color_from_query
  def color_fallback? = results && @color_fallback

  def available_sorts = self.class.available_sorts(@metrics, @sort)

  # Whether anything narrows the catalog (sorting does not).
  def filtered? = mode.present? || hue.present? || color.present? || video? || query.present?

  def results
    compute!
    @results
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
    compute!
    @mode_counts
  end

  def hue_counts
    compute!
    @hue_counts
  end

  def video_count
    compute!
    @video_count
  end

  # URL params for a link that keeps the current state and changes some keys.
  def params_for(**changes)
    base = { mode: mode, hue: hue, video: ("1" if video?), q: query.presence,
             color: (@color unless @color_from_query),
             sort: (sort unless sort == @default_sort), page: nil }
    # Replacing or clearing a color inferred from `q` must also drop that hex query.
    base[:q] = nil if @color_from_query && (changes.key?(:color) || changes.key?(:hue)) && !changes.key?(:q)
    base.merge(changes).compact
  end

  private

  # Single pass over `searched` to compute matching themes and all facet counts together.
  def compute!
    return if @computed

    @computed = true
    base = searched
    if color
      themes = narrow(base, mode:, hue:, video: video?)
      @results = by_color(themes)
      @mode_counts = {}
      @hue_counts = {}
      @video_count = nil
      return
    end

    filtered = []
    mode_counts = Hash.new(0)
    hue_counts = Hash.new(0)
    video_count = 0

    base.each do |t|
      m_ok = !mode || t.mode == mode
      h_ok = !hue || t.hue == hue
      v_ok = !video? || t.video?

      mode_counts[t.mode] += 1 if h_ok && v_ok
      hue_counts[t.hue] += 1 if m_ok && v_ok
      video_count += 1 if m_ok && h_ok && t.video?
      filtered << t if m_ok && h_ok && v_ok
    end

    @results = self.class.sort_themes(filtered, sort, metrics: @metrics)
    @mode_counts = mode_counts
    @hue_counts = hue_counts
    @video_count = video_count
  end

  # The themes the search text leaves, before mode and hue.
  def searched
    @searched ||= begin
      themes = catalog.themes
      if query.present? && !@color_from_query
        q = query.downcase
        themes = themes.select { |t| t.search_haystack.include?(q) }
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
    if matching.size < COLOR_MIN_RESULTS
      @color_fallback = matching.empty? && scored.any?
      matching = scored.first(COLOR_MIN_RESULTS)
    else
      @color_fallback = false
    end
    matching.map(&:last)
  end
end
