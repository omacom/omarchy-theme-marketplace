# Filtering, searching, sorting and paging over the catalog, driven by URL params so
# every gallery state is shareable.
#
# The filters are independent and combine: `mode` (dark/light), `hue` (a color bucket) or `color`
# (any hex, closest first), `video` (themes with a video wallpaper), `super` (superthemes), and
# the search text `q`. Links made before the filters were split
# carried a single `filter=` value (all/dark/light/<hue>); those still work.
class ThemeQuery
  PER_PAGE = 24
  # On phones, where the gallery is one column, the page's themes come up this many at a time.
  PHONE_STEP = 8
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

  # Words of a search that count, and the longest one worth a spelling suggestion.
  MAX_WORDS = 8
  MAX_WORD_LENGTH = 30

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
    @supertheme = params[:super].to_s == "1"
    @default_sort = self.class.default_sort(@metrics)
    @sort = SORTS.key?(params[:sort].to_s) ? params[:sort].to_s : @default_sort
    @page = [ params[:page].to_i, 1 ].max
  end

  def video? = @video
  def supertheme? = @supertheme
  def color_from_query? = @color_from_query
  def color_fallback? = results && @color_fallback

  def available_sorts = self.class.available_sorts(@metrics, @sort)

  # Whether anything narrows the catalog (sorting does not).
  def filtered? = mode.present? || hue.present? || color.present? || video? || supertheme? || query.present?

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

  # Whether a phone starts with only the first PHONE_STEP of them. An address that asks for more
  # pages shows everything it names; it is also where "Load more" leads without JavaScript.
  def folded? = page == 1 && shown > PHONE_STEP

  # Only the current page's themes: what "Load more" appends to the ones already on screen.
  def page_results = results.slice((current_page - 1) * PER_PAGE, PER_PAGE) || []

  # For a search nothing matches: the same search with its unknown words respelled, when that finds
  # something under the current filters. nil otherwise.
  def suggestion
    return if query.blank? || color || searched.any?

    words = search_words(query).map do |word|
      next word if word.size > MAX_WORD_LENGTH || catalog.themes.any? { |t| t.search_haystack.include?(word) }
      catalog.spelled_like(word) || (return nil)
    end
    respelled = words.join(" ")
    respelled if self.class.new(catalog, params_for(q: respelled), metrics:).results.any?
  end

  # How many themes each mode / hue / video / super chip would show with the other filters as they are.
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

  def supertheme_count
    compute!
    @supertheme_count
  end

  # URL params for a link that keeps the current state and changes some keys.
  def params_for(**changes)
    base = { mode: mode, hue: hue, video: ("1" if video?), super: ("1" if supertheme?), q: query.presence,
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
      themes = narrow(base, mode:, hue:, video: video?, supertheme: supertheme?)
      @results = by_color(themes)
      @mode_counts = {}
      @hue_counts = {}
      @video_count = nil
      @supertheme_count = nil
      return
    end

    filtered = []
    mode_counts = Hash.new(0)
    hue_counts = Hash.new(0)
    video_count = 0
    supertheme_count = 0

    base.each do |t|
      m_ok = !mode || t.modes.include?(mode)
      h_ok = !hue || t.hue == hue
      v_ok = !video? || t.video?
      s_ok = !supertheme? || t.supertheme?

      # A theme with both modes counts under each.
      t.modes.each { |m| mode_counts[m] += 1 } if h_ok && v_ok && s_ok
      hue_counts[t.hue] += 1 if m_ok && v_ok && s_ok
      video_count += 1 if m_ok && h_ok && s_ok && t.video?
      supertheme_count += 1 if m_ok && h_ok && v_ok && t.supertheme?
      filtered << t if m_ok && h_ok && v_ok && s_ok
    end

    @results = names_first(self.class.sort_themes(filtered, sort, metrics: @metrics))
    @mode_counts = mode_counts
    @hue_counts = hue_counts
    @video_count = video_count
    @supertheme_count = supertheme_count
  end

  # "tokyo-night" and "night tokyo" both ask for themes with both words.
  def search_words(text) = text.downcase.split(/[\s_-]+/).reject(&:empty?).uniq.first(MAX_WORDS).presence || [ text.downcase ]

  # A search puts themes named what was typed first, then those with the most of its words in their
  # name, whatever the sort; the sort orders the themes within each of those groups.
  def names_first(themes)
    return themes if query.blank?

    words = search_words(query)
    typed = words.join(" ")
    themes.each_with_index.sort_by { |t, i|
      name = t.name_downcase
      exact = search_words(name).join(" ") == typed
      [ exact ? 0 : 1, words.count { |w| !name.include?(w) }, i ]
    }.map(&:first)
  end

  # The themes that have every word of the search somewhere (name, artist, tags, description, mode
  # or color), in any order, before the mode and hue filters.
  def searched
    @searched ||= begin
      themes = catalog.themes
      if query.present? && !@color_from_query
        words = search_words(query)
        themes = themes.select { |t| words.all? { |w| t.search_haystack.include?(w) } }
      end
      themes
    end
  end

  def narrow(themes, mode: nil, hue: nil, video: false, supertheme: false)
    themes = themes.select { |t| t.modes.include?(mode) } if mode
    themes = themes.select { |t| t.hue == hue } if hue
    themes = themes.select(&:video?) if video
    themes = themes.select(&:supertheme?) if supertheme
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
