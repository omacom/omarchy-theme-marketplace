# The pictures /stats offers for posting on X: 1600×900 PNGs of its charts and lists, in the page's
# own dark design. Each is one SVG in the page's CSS pixels (an 800×450 page), drawn at twice the
# size: a card like the page's under the site's lockup. Stats works out every figure; the pictures
# in the lists come from the catalog's previews and GitHub.
#
#   StatsImage.new(stats).draw("catalog-growth", timeframe: "1W", lines: "10")   # => PNG bytes
class StatsImage < OgImage
  include ChartHelper

  # Bump to change every cache key when the design changes.
  DESIGN = 1
  # X takes four pictures in a post; these are the first choices, in order.
  SERIES = %w[overview catalog-growth install-growth themes colors].freeze
  SERIES_SIZE = 4

  PAGE = [ 800, 450 ].freeze
  SCALE = 2
  EDGE = 24
  # The card under the lockup: x, y, width, height.
  CARD = [ EDGE, 62, PAGE[0] - EDGE * 2, PAGE[1] - 62 - EDGE ].freeze
  PAD = 18
  BLOCK = 12 # the squares under the lines, as in chart_controller.js

  # The page's dark tokens (application.css) as hex.
  BACKGROUND = "#0a0a0a"
  SURFACE = "#171717"
  MUTED = "#262626"
  BORDER = "#404040"
  TEXT = "#f5f5f5"
  QUIET = "#a1a1a1"
  PRIMARY = "#9ece6a"

  MONO = "JetBrains Mono"
  HEADING = "Geist"
  MONO_ADVANCE = 0.6 # em, the width of every character

  LOGO = Rails.root.join("public/brand/omarchy-logo.svg").read[/ d="([^"]+)"/, 1].freeze

  class << self
    # The pictures there is data for, as { name => title }.
    def titles(stats)
      titles = { "overview" => "Stats" }
      titles["catalog-growth"] = "Themes and artists" if stats.catalog_growth.drawable?
      titles["install-growth"] = "Installs" if stats.install_growth.drawable?
      titles["colors"] = "Themes by color"
      titles["tags"] = "Popular tags" if stats.tags.any?
      titles["themes"] = "Top themes"
      stats.top_themes.each { |board| titles["themes-#{board[:key]}"] = board[:label] }
      stats.top_artists.each { |board| titles["artists-#{board[:key]}"] = "Top artists by #{board[:label].downcase}" }
      titles
    end

    def series(stats) = (SERIES & titles(stats).keys).first(SERIES_SIZE)

    def key(stats, *parts)
      digest("stats", DESIGN, Date.current, stats.catalog.generated_at, stats.metrics.generated_at, *parts)
    end
  end

  def initialize(stats)
    super()
    @stats = stats
  end

  # `timeframe` is a key of TIMEFRAMES and `lines` says which lines show ("10" is only the first of
  # two), for the charts only; anything else means all of it.
  def draw(name, timeframe: nil, lines: nil)
    kind, key = name.split("-", 2)
    body = case name
    when "overview" then overview
    when "catalog-growth" then growth(@stats.catalog_growth, "Themes and artists", timeframe, lines)
    when "install-growth" then growth(@stats.install_growth, "Installs", timeframe, lines)
    when "colors" then bars("Themes by color", @stats.hues.map { |h| h.merge(color: ThemeQuery::HUE_SWATCHES[h[:key]]) })
    when "tags" then bars("Popular tags", @stats.tags, fade: true)
    when "themes" then theme_boards
    else kind == "themes" ? theme_board(key) : artist_board(key)
    end
    page(body)
  end

  private

  def page(body)
    width, height = PAGE
    document = <<~SVG
      <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="#{width * SCALE}" height="#{height * SCALE}" viewBox="0 0 #{width} #{height}">
        #{rect(0, 0, width, height, BACKGROUND)}
        #{lockup}
        #{label("#{Date.current.strftime("%b %-d, %Y")} · themes.omarchy.org", width - EDGE, 41, size: 11, color: QUIET, anchor: "end")}
        #{body}
      </svg>
    SVG
    Vips::Image.svgload_buffer(document).flatten.pngsave_buffer(compression: 6, keep: :none)
  end

  # The header's: the wordmark, then the label in mono caps.
  def lockup
    height = 17
    width = height * 4131 / WORDMARK_HEIGHT
    mark = WORDMARK.sub(/<svg[^>]*>/, %(<svg x="#{EDGE}" y="28" width="#{width.round(2)}" height="#{height}" viewBox="0 0 4131 950">)).gsub("currentColor", PRIMARY)
    mark + label(BRAND_LABEL, EDGE + width + 8, 41, size: 11.5, weight: 700, tracking: 0.46)
  end

  # The big numbers, in the page's grid of tiles.
  def overview
    x, y, width, height = CARD
    gap = 12
    w = (width - gap * 3) / 4
    h = (height - gap) / 2
    @stats.tiles.each_with_index.map { |tile, i| tile(tile, x + (i % 4) * (w + gap), y + (i / 4) * (h + gap), w, h) }.join
  end

  def tile(tile, x, y, w, h)
    pad = 14
    inner = w - pad * 2
    lines = wrap(tile[:detail], inner, 11)
    first = y + h - pad - 3 - (lines.size - 1) * 16
    picture = tile[:icon] == :mark ? glyph(LOGO, x + w - pad - 13, y + pad, 13, PRIMARY, box: 1200) : icon(tile[:icon], x + w - pad - 14, y + pad, 14, QUIET)
    [ card(x, y, w, h), picture,
      label(tile[:label].upcase, x + pad, y + pad + 11, size: 10.5, color: QUIET, font: HEADING, weight: 600, tracking: 1),
      label(delimited(tile[:value]), x + pad - 1, y + pad + 66, size: 42, color: PRIMARY, font: HEADING, weight: 600, tracking: -1),
      (square_bar(x + pad, first - 28, inner, tile[:pct]) if tile[:pct]),
      *lines.each_with_index.map { |line, i| label(line, x + pad, first + i * 16, size: 11, color: QUIET) } ].join
  end

  # A line chart, as chart_controller.js shows it.
  def growth(growth, title, timeframe, lines)
    timeframe = "ALL" unless TIMEFRAMES.key?(timeframe)
    frame = chart_frames(growth)[TIMEFRAMES.keys.index(timeframe)]
    lines = frame[:scales].keys.first unless frame[:scales].key?(lines)
    ticks = frame[:scales][lines]
    colors = [ PRIMARY, TEXT ]
    shown = growth.series.each_index.select { |i| lines[i] == "1" }

    x, y, width, height = CARD
    left = (x + PAD + ticks.map { |t| delimited(t).size }.max * 11 * MONO_ADVANCE + 12).ceil
    right = x + width - PAD - 4
    top = y + 62
    bottom = y + height - 40
    plot = { left:, top:, width: right - left, height: bottom - top, from: frame[:from], last: growth.dates.size - 1, ticks: }

    parts = [ card(*CARD), heading(title, (TIMEFRAMES[timeframe].first unless frame[:from].zero?)) ]
    parts << legend(growth.series.values_at(*shown), colors.values_at(*shown))
    ticks.each do |tick|
      at = bottom - (tick - ticks.first).fdiv(ticks.last - ticks.first) * plot[:height]
      parts << rect(left, at - 0.5, plot[:width], 1, BORDER, tick == ticks.first ? 1 : 0.3)
      parts << label(delimited(tick), left - 12, at + 4, size: 11, color: QUIET, anchor: "end")
    end
    frame[:dates].each do |date, percent|
      anchor = { 0 => "start", 100 => "end" }.fetch(percent.to_i, "middle")
      parts << label(date, left + percent / 100 * plot[:width], bottom + 20, size: 11, color: QUIET, anchor:)
    end
    shown.each { |i| parts << line(growth.series[i][:values], plot, colors[i], [ 0.35, 0.14 ][i], i) }
    parts.join
  end

  # One line, the squares fading out under it and the dot on its last day.
  def line(values, plot, color, wash, id)
    left, top, width, height = plot.values_at(:left, :top, :width, :height)
    base = top + height
    low, high = plot[:ticks].first, plot[:ticks].last
    days = (plot[:last] - plot[:from]).fdiv(width) # per pixel
    drop = ->(at) { (value_at(values, [ plot[:from] + at * days, plot[:last] ].min) - low).fdiv(high - low) * height }

    # Every pixel, so the curve and the area under it are the page's.
    outline = (0..width).map { |at| "#{left + at},#{(base - drop.(at)).round(2)}" }.join(" ")
    squares = (0...width).step(BLOCK).each_with_index.flat_map do |at, column|
      rows = ([ drop.(at), drop.([ at + BLOCK, width ].min) ].max / BLOCK).ceil
      Array.new(rows) do |row|
        fade = (row + 1).fdiv(rows) * (0.82 + 0.36 * scatter(column, row))
        rect(left + at, base - (row + 1) * BLOCK, [ BLOCK, width - at ].min, BLOCK, color, (wash * fade).round(3))
      end
    end
    end_y = (base - drop.(width)).round(2)
    <<~SVG
      <clipPath id="area#{id}"><polygon points="#{outline} #{left + width},#{base} #{left},#{base}"/></clipPath>
      <g clip-path="url(#area#{id})" shape-rendering="crispEdges">#{squares.join}</g>
      <polyline points="#{outline}" fill="none" stroke="#{color}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round"/>
      <circle cx="#{left + width}" cy="#{end_y}" r="8" fill="#{color}" fill-opacity="0.25"/>
      <circle cx="#{left + width}" cy="#{end_y}" r="4" fill="#{color}"/>
    SVG
  end

  # chart_controller.js#valueAt: a value on a day, between days too, along the curve chart_path draws.
  def value_at(values, day)
    i = [ day.floor, values.size - 2 ].min
    t = day - i
    rise = ->(n) { values[n + 1] - values[n] }
    slope = lambda do |n|
      next rise.(0) if n.zero?
      next rise.(n - 1) if n == values.size - 1
      a, b = rise.(n - 1), rise.(n)
      a * b <= 0 ? 0 : (2.0 * a * b) / (a + b)
    end
    values[i] + rise.(i) * t * t * (3 - 2 * t) + slope.(i) * t * (1 - t)**2 - slope.(i + 1) * t * t * (1 - t)
  end

  # chart_controller.js#scatter: 0 to 1, the same for a square every time.
  def scatter(column, row)
    n = Math.sin(column * 127.1 + row * 311.7) * 43_758.5453
    n - n.floor
  end

  def legend(series, colors)
    x, y, width, = CARD
    right = x + width - PAD
    series.zip(colors).reverse.map do |line, color|
      count = delimited(line[:values].last)
      name = line[:label]
      text_x = right - (count.size + 1 + name.size) * 13 * MONO_ADVANCE
      parts = label(count, right, y + PAD + 11, size: 13, weight: 700, anchor: "end") +
        label(name, text_x, y + PAD + 11, size: 13, color: QUIET) +
        %(<circle cx="#{text_x - 12}" cy="#{y + PAD + 6.5}" r="4" fill="#{color}"/>)
      right = text_x - 40
      parts
    end.join
  end

  def bars(title, rows, fade: false)
    x, y, width, height = CARD
    max = rows.map { |r| r[:count] }.max
    top = y + 46
    step = [ (height - 46 - 12).fdiv(rows.size), 40 ].min
    left = x + PAD + 120
    right = x + width - PAD
    rows.each_with_index.map do |row, i|
      middle = top + step * (i + 0.5)
      share = row[:count].fdiv(max)
      label(truncate(row[:label], 108, 13), x + PAD, middle + 4.5, size: 13) +
        square_bar(left, middle - 4, right - 52 - left, share * 100, color: row[:color] || PRIMARY, opacity: fade ? 0.2 + 0.8 * share : 1) +
        label(delimited(row[:count]), right, middle + 4.5, size: 13, color: QUIET, anchor: "end")
    end.unshift(card(*CARD), heading(title)).join
  end

  # 8px squares 2px apart, as in shared/_square_bar.
  def square_bar(x, y, width, percent, color: PRIMARY, opacity: 1)
    count = ((width + 2) / 10).floor
    filled = [ (count * percent / 100.0).round, 1 ].max
    Array.new(count) { |i| i < filled ? rect(x + i * 10, y, 8, 8, color, opacity.round(2)) : rect(x + i * 10, y, 8, 8, MUTED, 0.6) }.join
  end

  # All the theme lists side by side, or the only one there is.
  def theme_boards
    boards = @stats.top_themes
    return theme_board(boards.first[:key]) if boards.one?

    pictures = prefetch_urls(boards.flat_map { |b| b[:rows].map { |theme, _| theme.thumb } })
    x, y, width, height = CARD
    gap = 12
    w = (width - gap * (boards.size - 1)).fdiv(boards.size).round(2)
    boards.each_with_index.map do |board, i|
      left = x + i * (w + gap)
      card(left, y, w, height) + label(board[:label], left + 14, y + 27, size: 13.5, weight: 700) +
        rows(board[:rows], left + 14, y + 40, w - 28, height - 46) do |(theme, count), row_x, middle, right|
          picture(pictures[theme.thumb], row_x, middle - 16, 57, 32, theme.placeholder) +
            label(truncate(self.class.card_name(theme), right - row_x - 67, 12), row_x + 67, middle - 3, size: 12, weight: 700) +
            icon(board[:icon], row_x + 67, middle + 4, 11, QUIET) +
            label(delimited(count), row_x + 82, middle + 14, size: 11, color: QUIET)
        end
    end.join
  end

  def theme_board(key)
    board = @stats.top_themes.find { |b| b[:key] == key }
    pictures = prefetch_urls(board[:rows].map { |theme, _| theme.thumb })
    list(board[:label], board[:rows]) do |(theme, count), x, middle, right|
      picture(pictures[theme.thumb], x, middle - 22, 78, 44, theme.placeholder) +
        label(truncate(self.class.card_name(theme), right - x - 190, 15), x + 94, middle - 3, size: 15, weight: 700) +
        label(theme.artist_login, x + 94, middle + 15, size: 12, color: QUIET) +
        figure(board[:icon], count, right, middle)
    end
  end

  def artist_board(key)
    board = @stats.top_artists.find { |b| b[:key] == key }
    avatar = ->(artist) { "https://github.com/#{ERB::Util.url_encode(artist[:login])}.png?size=88" }
    pictures = prefetch_urls(board[:artists].map(&avatar))
    list("Top artists", board[:artists], "by #{board[:label].downcase}") do |artist, x, middle, right|
      quiet = ->(name) { name == key ? TEXT : QUIET }
      picture(pictures[avatar.(artist)], x, middle - 20, 40, 40, MUTED) +
        label(truncate(artist[:login], right - x - 340, 15), x + 56, middle + 5, size: 15, weight: 700) +
        label("#{artist[:count]} #{"theme".pluralize(artist[:count])}", right - 190, middle + 5, size: 13, color: quiet.("themes"), anchor: "end") +
        (artist[:stars].positive? ? figure(:star, artist[:stars], right - 90, middle, quiet.("stars")) : "") +
        (artist[:installs].positive? ? figure(:download, artist[:installs], right, middle, quiet.("installs")) : "")
    end
  end

  # A ranked list filling the card.
  def list(title, items, detail = nil, &)
    x, y, width, height = CARD
    card(*CARD) + heading(title, detail, caps: false) + rows(items, x + PAD, y + 44, width - PAD * 2, height - 52, &)
  end

  # Numbered rows with hairlines between them; the block draws one, given its middle and both ends.
  def rows(items, x, y, width, height)
    step = height.fdiv(Stats::TOP)
    items.each_with_index.map do |item, i|
      middle = y + step * (i + 0.5)
      (i.zero? ? "" : rect(x, y + step * i, width, 1, BORDER, 0.7)) +
        label(i + 1, x + 9, middle + 5, size: 13.5, color: QUIET, font: HEADING, weight: 600, anchor: "end") +
        yield(item, x + 21, middle, x + width)
    end.join
  end

  # A count with its icon, ending at `right`.
  def figure(name, count, right, middle, color = TEXT)
    count = delimited(count)
    icon(name, right - count.size * 14 * MONO_ADVANCE - 21, middle - 8, 15, color) +
      label(count, right, middle + 5, size: 14, color:, anchor: "end")
  end

  def heading(title, detail = nil, caps: true)
    x, y, = CARD
    size, tracking = caps ? [ 13, 0.65 ] : [ 15, 0 ]
    title = title.upcase if caps
    detail = detail.upcase if caps && detail
    label(title, x + PAD, y + PAD + 11, size:, tracking:, weight: 700) +
      (detail ? label(detail, x + PAD + (title.size + 1) * (size * MONO_ADVANCE + tracking), y + PAD + 11, size:, tracking:, color: QUIET) : "")
  end

  def card(x, y, w, h)
    rect(x, y, w, h, SURFACE) +
      %(<rect x="#{x + 0.5}" y="#{y + 0.5}" width="#{w - 1}" height="#{h - 1}" fill="none" stroke="#{TEXT}" stroke-opacity="0.1"/>)
  end

  # A remote picture cropped to fill the box, with the page's border; `color` when there is none.
  def picture(bytes, x, y, w, h, color)
    image = begin
      bytes && thumbnail(bytes, w * SCALE, h * SCALE)
    rescue Vips::Error => e
      Rails.logger.warn("[stats_image] #{e.message}")
      nil
    end
    incomplete unless image
    inside = image ? %(<image x="#{x}" y="#{y}" width="#{w}" height="#{h}" xlink:href="data:image/png;base64,#{Base64.strict_encode64(image.pngsave_buffer(keep: :none))}"/>) : rect(x, y, w, h, Color.normalize(color) || MUTED)
    inside + %(<rect x="#{x + 0.5}" y="#{y + 0.5}" width="#{w - 1}" height="#{h - 1}" fill="none" stroke="#{BORDER}"/>)
  end

  def icon(name, x, y, size, color) = glyph(IconsHelper::ICON_PATHS.fetch(name), x, y, size, color)

  def glyph(path, x, y, size, color, box: 24)
    %(<path d="#{path}" fill="#{color}" fill-rule="evenodd" transform="translate(#{x.round(2)} #{y.round(2)}) scale(#{size.fdiv(box)})"/>)
  end

  def rect(x, y, w, h, color, opacity = 1)
    %(<rect x="#{x.round(2)}" y="#{y.round(2)}" width="#{w}" height="#{h}" fill="#{color}"#{%( fill-opacity="#{opacity}") unless opacity == 1}/>)
  end

  # Text from its baseline.
  def label(string, x, y, size:, color: TEXT, font: MONO, weight: 400, anchor: "start", tracking: 0)
    %(<text x="#{x.round(2)}" y="#{y.round(2)}" fill="#{color}" font-family="#{font}" font-size="#{size}" font-weight="#{weight}" text-anchor="#{anchor}" letter-spacing="#{tracking}">#{ERB::Util.html_escape(string)}</text>)
  end

  def truncate(string, width, size)
    string.to_s.truncate([ (width / (size * MONO_ADVANCE)).floor, 2 ].max, omission: "…")
  end

  def wrap(string, width, size)
    limit = (width / (size * MONO_ADVANCE)).floor
    string.split.each_with_object([ +"" ]) do |word, lines|
      lines << +"" if lines.last.present? && lines.last.size + 1 + word.size > limit
      lines.last << " " unless lines.last.empty?
      lines.last << word
    end
  end

  def delimited(number) = ActiveSupport::NumberHelper.number_to_delimited(number)
end
