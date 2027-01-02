require "net/http"

# The Open Graph share cards for theme, artist and collection pages and /random: 1200×630 JPEGs drawn
# with libvips. Shapes are small SVGs, text is Pango in JetBrains Mono (vendor/fonts, static cuts of the site's web
# font), and the screenshots come from the catalog's preview URLs. Every color, name and number
# comes from the catalog; a theme's card is drawn in that theme's own palette, an artist's and a
# collection's in the site's dark one. All carry the site header's lockup: the Omarchy wordmark in the primary color
# (on a theme card, the theme's accent nudged for contrast, as on its page) and "THEME MARKETPLACE".
#
#   OgImage.new.theme_card(theme)            # => JPEG bytes
#   OgImage.new.artist_card(login, themes)
#   OgImage.new.collection_card(collection)
#   OgImage.new.random_card(themes)          # /random, "Surprise me"
#
# A screenshot or avatar that can't be fetched is drawn without (a palette panel, an initial), and
# `complete?` turns false so the caller can avoid keeping that card for long.
class OgImage
  # Bump to change every cache key when the design changes.
  VERSION = 2

  WIDTH = 1200
  HEIGHT = 630
  MARGIN = 64
  SHOT_WIDTH = 720
  SHOT_HEIGHT = 405 # 16:9, like the previews
  SHOT_X = WIDTH - MARGIN - SHOT_WIDTH
  SHOT_Y = (HEIGHT - SHOT_HEIGHT) / 2
  TEXT_WIDTH = SHOT_X - MARGIN - 48
  RADIUS = 14
  # The panel on the card for /random: a grid of squares with a question mark in the middle.
  PANEL_COLOR = "#141414"
  PANEL_COLUMNS = 33
  PANEL_ROWS = 14
  PANEL_CELL = 32
  QUESTION_MARK = [
    " ##### ",
    "#######",
    "##   ##",
    "     ##",
    "   ####",
    "   ### ",
    "   ##  ",
    "       ",
    "   ##  ",
    "   ##  "
  ].freeze
  SWATCH_KEYS = %w[accent red yellow green cyan blue magenta].freeze
  # The header's wordmark (public/brand) and label, at about 1.7× the header's size.
  WORDMARK = Rails.root.join("public/brand/omarchy-wordmark.svg").read.freeze
  WORDMARK_HEIGHT = 950.0 # its viewBox
  MARK_HEIGHT = 29
  BRAND_Y = 52 # in the top margin, clear of the screenshots, so it can run as wide as it needs
  BRAND_LABEL = "THEME MARKETPLACE"

  # The site's own dark theme (neutral-950/100/400 and the dark --primary), for artist cards.
  SITE_COLORS = { background: "#0a0a0a", foreground: "#f5f5f5", muted: "#a3a3a3", accent: "#9fc65c" }.freeze

  FONTS = %w[JetBrainsMono-Regular.ttf JetBrainsMono-Bold.ttf Geist-SemiBold.ttf].map { |f| Rails.root.join("vendor/fonts", f).to_s }.freeze
  CJK = /[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\u3000-\u303f\u30fb\u30fc\uff00-\uffef]+/
  FETCH_TIMEOUT = 4
  MAX_BYTES = 8.megabytes
  # Remote pictures are decoded only in these formats; libvips can read many more.
  LOADERS = %w[jpegload_buffer pngload_buffer webpload_buffer].freeze

  # How remote images are read: a callable taking a URL and returning bytes or nil. Tests replace it
  # so they never touch the network.
  class_attribute :fetcher, default: ->(url) { OgImage.fetch(url) }

  def self.theme_key(theme)
    digest(theme.slug, card_name(theme), theme.artist_login, theme.image, theme.colors)
  end

  # The theme's name without Chinese, Japanese and Korean characters, which JetBrains Mono lacks and
  # the server would draw as boxes: "Frost Echo (寒星雪偶)" is "Frost Echo". The slug if nothing is left.
  def self.card_name(theme)
    theme.name.to_s.gsub(CJK, "").gsub(/\(\s*\)/, "").squish.presence || theme.slug
  end

  def self.artist_key(login, themes)
    shown = card_themes(themes)
    digest(login, themes.size, themes.sum(&:stars), shown.map { |t| [ t.slug, t.image ] })
  end

  def self.collection_key(collection)
    shown = collection.themes.first(3)
    digest("collection", collection.slug, collection.title, collection.size, shown.map { |t| [ t.slug, t.image ] })
  end

  def self.random_key(themes)
    digest("random", accents(themes))
  end

  # Every accent in the catalog once, around the color wheel, without the near-greys.
  def self.accents(themes)
    themes.filter_map { |t| Color.normalize(t.accent) }.uniq
      .map { |hex| [ hex, Color.oklab(hex) ] }
      .select { |_, (_, a, b)| Math.hypot(a, b) > 0.06 }
      .sort_by { |hex, (_, a, b)| [ Math.atan2(b, a), hex ] }.map(&:first)
  end

  def self.digest(*parts) = Digest::SHA256.hexdigest([ VERSION, *parts ].to_json)[0, 20]

  # Up to three of an artist's themes for their card: featured first, then the most starred.
  def self.card_themes(themes)
    themes.sort_by { |t| [ t.featured? ? 0 : 1, -t.stars, t.name.downcase ] }.first(3)
  end

  def self.fetch(url, redirects: 2)
    uri = URI(url)
    return unless uri.is_a?(URI::HTTP) && uri.host.present?

    redirect_to = nil
    body = nil
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                    open_timeout: FETCH_TIMEOUT, read_timeout: FETCH_TIMEOUT) do |http|
      http.request_get(uri.request_uri) do |response|
        case response
        when Net::HTTPSuccess
          content_length = response["content-length"]
          return nil if content_length && content_length.to_i > MAX_BYTES

          chunks = String.new(encoding: Encoding::BINARY)
          response.read_body do |chunk|
            chunks << chunk
            return nil if chunks.bytesize > MAX_BYTES
          end
          body = chunks
        when Net::HTTPRedirection
          if redirects.positive? && response["location"].present?
            next_uri = URI.join(uri, response["location"])
            if next_uri.is_a?(URI::HTTP) && next_uri.host.present? && !(uri.scheme == "https" && next_uri.scheme != "https")
              redirect_to = next_uri.to_s
            end
          end
          break
        else
          break
        end
      end
    end
    return fetch(redirect_to, redirects: redirects - 1) if redirect_to

    body
  rescue StandardError => e
    Rails.logger.warn("[og_image] #{url}: #{e.class}: #{e.message}")
    nil
  end

  # libvips is loaded with the first card rather than at boot: Puma's cluster mode forks its workers
  # from a booted app, and libvips does not survive fork() once its threads have started. Pango finds
  # the fonts once their files are registered; vips keeps them for the life of the process. Only its
  # fontconfig backend reads them, which is not the default on macOS.
  def self.load_fonts
    ENV["PANGOCAIRO_BACKEND"] ||= "fontconfig"
    require "vips"
    @fonts_loaded ||= FONTS.each { |path| Vips::Image.text(".", fontfile: path) } && true
  end

  def initialize
    self.class.load_fonts
    @complete = true
  end

  def complete? = @complete

  def theme_card(theme)
    colors = theme_colors(theme)
    layers = []

    layers << [ brand(colors[:accent], colors[:foreground]), MARGIN, BRAND_Y ]
    name = fit_text(self.class.card_name(theme), color: colors[:foreground], max: 60, min: 30, width: TEXT_WIDTH, height: 260)
    name_y = SHOT_Y - 6 # the cap height lines up with the screenshot's top edge
    layers << [ name, MARGIN, name_y ]
    layers << [ text("by #{theme.artist_login}", size: 24, color: colors[:muted], width: TEXT_WIDTH), MARGIN, name_y + name.height + 14 ]

    swatches = SWATCH_KEYS.filter_map { |key| Color.normalize(theme.colors[key]) }
    layers << [ swatch_row(swatches, colors[:foreground]), MARGIN, SHOT_Y + SHOT_HEIGHT - 32 ]

    layers.concat(framed_shot(theme, SHOT_WIDTH, SHOT_X, SHOT_Y, colors))
    layers << [ bar(colors[:accent]), 0, HEIGHT - 8 ]

    render(colors[:background], layers)
  end

  def artist_card(login, themes)
    colors = SITE_COLORS
    shown = self.class.card_themes(themes)
    stars = themes.sum(&:stars)
    avatar_url = "https://github.com/#{ERB::Util.url_encode(login)}.png?size=#{104 * 2}"
    prefetched = prefetch_urls([ avatar_url, *shown.filter_map(&:image) ])
    layers = []

    layers << [ brand(colors[:accent], colors[:foreground]), MARGIN, BRAND_Y ]
    layers << [ avatar(login, 104, colors, prefetched: prefetched), MARGIN, SHOT_Y ]
    name = fit_text(login, color: colors[:foreground], max: 56, min: 26, width: TEXT_WIDTH, height: 150)
    layers << [ name, MARGIN, SHOT_Y + 104 + 20 ]
    stats = [ "#{themes.size} #{"theme".pluralize(themes.size)}" ]
    stats << "#{stars} #{"star".pluralize(stars)}" if stars.positive?
    stats_line = text(stats.join(" · "), size: 22, color: colors[:muted], width: TEXT_WIDTH)
    layers << [ stats_line, MARGIN, SHOT_Y + SHOT_HEIGHT - stats_line.height ]

    layers.concat(fanned_shots(shown, colors, prefetched: prefetched))
    layers << [ bar(colors[:accent]), 0, HEIGHT - 8 ]

    render(colors[:background], layers)
  end

  # A collection: its title in the site's mono caps, and its first three themes as a cascade.
  def collection_card(collection)
    colors = SITE_COLORS
    shown = collection.themes.first(3)
    prefetched = prefetch_urls(shown.filter_map(&:image))
    layers = []

    layers << [ brand(colors[:accent], colors[:foreground]), MARGIN, BRAND_Y ]
    label = mono("COLLECTION", size: 19, color: colors[:accent])
    layers << [ label, MARGIN, SHOT_Y ]
    title = fit_text(collection.title.upcase, color: colors[:foreground], max: 56, min: 26, width: TEXT_WIDTH, height: 260)
    layers << [ title, MARGIN, SHOT_Y + label.height + 22 ]
    count = text("#{collection.size} #{"theme".pluralize(collection.size)}", size: 22, color: colors[:muted], width: TEXT_WIDTH)
    layers << [ count, MARGIN, SHOT_Y + SHOT_HEIGHT - count.height ]

    layers.concat(fanned_shots(shown, colors, prefetched: prefetched))
    layers << [ bar(colors[:accent]), 0, HEIGHT - 8 ]

    render(colors[:background], layers)
  end

  # /random: "Surprise ? theme" across one wide panel, under the centered lockup.
  def random_card(themes)
    colors = SITE_COLORS
    lockup = brand(colors[:accent], colors[:foreground])
    panel = mystery_panel(self.class.accents(themes))
    panel_x = (WIDTH - panel.width) / 2
    panel_y = 106
    # The words stand equally far from the part of the question mark beside them: at their height its
    # left side is only the stem, three squares in, so "Surprise" tucks in under the hook. They share a
    # baseline: images of text are cropped to the ink, so each word is placed by its height without the
    # letter that hangs below the line.
    half_mark = QUESTION_MARK.first.size * PANEL_CELL / 2
    stem = WIDTH / 2 - half_mark + 3 * PANEL_CELL
    word = ->(string) { text(string, size: 72, color: colors[:foreground], weight: :bold) }
    before, after = word.("Surprise"), word.("theme")
    baseline = panel_y + (panel.height + after.height) / 2

    render(colors[:background], [
      [ lockup, (WIDTH - lockup.width) / 2, 42 ],
      *framed(panel, panel_x, panel_y, colors),
      [ before, stem - 48 - before.width, baseline - word.("Surrise").height ],
      [ after, WIDTH / 2 + half_mark + 48, baseline - after.height ],
      [ bar(colors[:accent]), 0, HEIGHT - 8 ]
    ])
  end

  private

  def theme_colors(theme)
    background = Color.normalize(theme.background) || "#1e1e1e"
    foreground = Color.normalize(theme.foreground) || "#e5e5e5"
    { background: background, foreground: foreground, muted: mix(foreground, background, 0.62),
      accent: legible_accent(theme.accent, background) || foreground }
  end

  # The theme's accent, moved towards white (or black, on a light theme) until it clears 3:1 against
  # the card's background: what PaletteHelper#theme_primary_style does for the theme's page.
  def legible_accent(accent, background)
    accent = Color.normalize(accent) or return
    bg = Color.rgb_from_hex(background)
    towards = Color.contrast(bg, [ 255, 255, 255 ]) >= Color.contrast(bg, [ 0, 0, 0 ]) ? [ 255, 255, 255 ] : [ 0, 0, 0 ]
    Color.hex_from_rgb(Color.ensure_contrast(Color.rgb_from_hex(accent), bg, towards))
  end

  # The site header's lockup: the Omarchy wordmark in the primary color, then the label in mono caps.
  def brand(mark_color, label_color)
    mark = Vips::Image.svgload_buffer(WORDMARK.sub('fill="currentColor"', %(fill="#{mark_color}")),
                                      scale: MARK_HEIGHT / WORDMARK_HEIGHT)
    label = mono(BRAND_LABEL, size: 19, color: label_color)
    gap = 12
    height = [ mark.height, label.height ].max
    svg(mark.width + gap + label.width, height, "")
      .composite([ mark, label ], [ :over, :over ], x: [ 0, mark.width + gap ],
                 y: [ (height - mark.height) / 2, (height - label.height) / 2 + 1 ])
  end

  # Bold mono caps with the header's .04em tracking.
  def mono(string, size:, color:)
    tracking = (size * 0.04 * 1024).round
    markup = %(<span foreground="#{color}" letter_spacing="#{tracking}">#{ERB::Util.html_escape(string)}</span>)
    Vips::Image.text(markup, font: "JetBrains Mono Bold #{size}", rgba: true)
  end

  # Fetch multiple remote image URLs concurrently so artist/collection cards don't serialize timeouts.
  def prefetch_urls(urls)
    unique = urls.compact.uniq
    return {} if unique.empty?

    threads = unique.index_with do |url|
      Thread.new { fetcher.call(url) }
    end
    threads.transform_values do |thread|
      thread.value
    rescue StandardError
      nil
    end
  end

  # One theme screenshot: drop shadow, the picture with rounded corners, and a hairline border.
  def framed_shot(theme, width, x, y, colors, prefetched: nil)
    height = width * 9 / 16
    picture = screenshot(theme, width, height, prefetched: prefetched) || palette_panel(theme, width, height)
    framed(picture, x, y, colors)
  end

  def framed(picture, x, y, colors)
    shadow_layer, pad = shadow(picture.width, picture.height)
    [ [ shadow_layer, x - pad, y - pad + 14 ],
      [ rounded(picture, RADIUS), x, y ],
      [ border(picture.width, picture.height, colors[:foreground]), x, y ] ]
  end

  # An artist's themes as a cascade: the first is in front, lowest and furthest left.
  def fanned_shots(themes, colors, prefetched: nil)
    return framed_shot(themes.first, SHOT_WIDTH, SHOT_X, SHOT_Y, colors, prefetched: prefetched) if themes.size == 1

    width = 600
    height = width * 9 / 16
    dx = 40
    dy = 60
    right = WIDTH - MARGIN
    steps = themes.size - 1
    top = (HEIGHT - (height + steps * dy)) / 2
    themes.each_with_index.reverse_each.flat_map do |theme, i|
      framed_shot(theme, width, right - width - (steps - i) * dx, top + (steps - i) * dy, colors, prefetched: prefetched)
    end
  end

  # A pixel question mark in the catalog's accents, in a field of dim ones like the home page's hero.
  # The field is seeded, so the panel is the same each time it is drawn.
  def mystery_panel(accents)
    accents = accents.presence || [ SITE_COLORS[:accent] ]
    field = Random.new(7)
    gap = 4
    pad = 8
    left = (PANEL_COLUMNS - QUESTION_MARK.first.size) / 2
    top = (PANEL_ROWS - QUESTION_MARK.size) / 2
    rects = (0...PANEL_ROWS).to_a.product((0...PANEL_COLUMNS).to_a).map do |row, column|
      lit = row >= top && column >= left && QUESTION_MARK[row - top]&.slice(column - left) == "#"
      color = accents[field.rand(accents.size)]
      opacity = 0.04 + 0.16 * field.rand**2
      if lit
        along = (row - top + column - left).fdiv(QUESTION_MARK.size + QUESTION_MARK.first.size - 2)
        color = legible_accent(accents[(along * (accents.size - 1)).round], PANEL_COLOR)
        opacity = 1
      end
      %(<rect x="#{pad + column * PANEL_CELL}" y="#{pad + row * PANEL_CELL}" width="#{PANEL_CELL - gap}" height="#{PANEL_CELL - gap}" fill="#{color}" fill-opacity="#{opacity.round(3)}"/>)
    end
    width = PANEL_COLUMNS * PANEL_CELL - gap + 2 * pad
    height = PANEL_ROWS * PANEL_CELL - gap + 2 * pad
    srgb(svg(width, height, %(<rect width="#{width}" height="#{height}" fill="#{PANEL_COLOR}"/>#{rects.join})))
  end

  def screenshot(theme, width, height, prefetched: nil)
    bytes = if theme.image
      prefetched ? prefetched[theme.image] : fetcher.call(theme.image)
    end
    return incomplete unless bytes

    thumbnail(bytes, width, height) || incomplete
  rescue Vips::Error => e
    Rails.logger.warn("[og_image] #{theme.slug} screenshot: #{e.message}")
    incomplete
  end

  # Stand-in for a missing screenshot: the theme's colors side by side.
  def palette_panel(theme, width, height)
    colors = theme.palette_strip.presence || [ "#333333" ]
    stripe = width.fdiv(colors.size)
    rects = colors.each_with_index.map do |hex, i|
      %(<rect x="#{(i * stripe).floor}" width="#{stripe.ceil + 1}" height="#{height}" fill="#{hex}"/>)
    end
    srgb(svg(width, height, rects.join))
  end

  def avatar(login, size, colors, prefetched: nil)
    url = "https://github.com/#{ERB::Util.url_encode(login)}.png?size=#{size * 2}"
    bytes = prefetched ? prefetched[url] : fetcher.call(url)
    picture = bytes && thumbnail(bytes, size, size)
    picture ? circle(picture, size) : initial_disc(login, size, colors)
  rescue Vips::Error
    initial_disc(login, size, colors)
  end

  # Stand-in for a missing avatar: the login's first letter on an accent disc.
  def initial_disc(login, size, colors)
    incomplete
    disc = svg(size, size, %(<circle cx="#{size / 2.0}" cy="#{size / 2.0}" r="#{size / 2.0}" fill="#{colors[:accent]}"/>))
    letter = text(login[0].to_s.upcase, size: size / 2, color: colors[:background], weight: :bold)
    disc.composite(letter, :over, x: [ (size - letter.width) / 2 ], y: [ (size - letter.height) / 2 ])
  end

  # A remote picture cropped to fill width×height, or nil when it isn't a JPEG, PNG or WebP.
  def thumbnail(bytes, width, height)
    return unless LOADERS.include?(Vips::Image.new_from_buffer(bytes, "").get("vips-loader"))

    srgb(Vips::Image.thumbnail_buffer(bytes, width, height: height, crop: :centre))
  end

  def incomplete
    @complete = false
    nil
  end

  # Text as an RGBA image. Sizes are pixels (Pango points at vips' 72 dpi).
  def text(string, size:, color:, weight: :regular, width: nil)
    font = weight == :bold ? "JetBrains Mono Bold #{size}" : "JetBrains Mono #{size}"
    tracking = weight == :bold ? -size * 20 : 0 # 1/1024 pt; a little tighter for headings
    markup = %(<span foreground="#{color}" letter_spacing="#{tracking}">#{ERB::Util.html_escape(string)}</span>)
    options = { font: font, rgba: true, wrap: :word_char }
    options[:width] = width if width
    Vips::Image.text(markup, **options)
  end

  # The largest size from `max` down to `min` at which `string` fits the box without breaking a word.
  def fit_text(string, max:, min:, width:, height:, color:)
    words = string.split
    max.step(min, -4) do |size|
      next if words.any? { |word| text(word, size: size, color: color, weight: :bold).width > width }

      image = text(string, size: size, color: color, weight: :bold, width: width)
      return image if image.height <= height
    end
    text(string, size: min, color: color, weight: :bold, width: width)
  end

  def swatch_row(colors, outline)
    size = 32
    gap = 8
    rects = colors.each_with_index.map do |hex, i|
      %(<rect x="#{i * (size + gap) + 0.5}" y="0.5" width="#{size - 1}" height="#{size - 1}" rx="8" fill="#{hex}" stroke="#{outline}" stroke-opacity="0.15"/>)
    end
    svg([ colors.size * (size + gap) - gap, 1 ].max, size, rects.join)
  end

  def bar(color) = svg(WIDTH, 8, %(<rect width="#{WIDTH}" height="8" fill="#{color}"/>))

  def border(width, height, color)
    svg(width, height, %(<rect x="0.5" y="0.5" width="#{width - 1}" height="#{height - 1}" rx="#{RADIUS}" fill="none" stroke="#{color}" stroke-opacity="0.18"/>))
  end

  # A soft shadow for a width×height card, and how far it reaches past the card on each side.
  # Blurred at a quarter of the size and scaled back up: the same soft edge for a fraction of the work.
  def shadow(width, height)
    pad = 48
    scale = 4
    shape = svg((width + pad * 2) / scale, (height + pad * 2) / scale,
                %(<rect x="#{pad / scale}" y="#{pad / scale}" width="#{width / scale}" height="#{height / scale}" rx="#{RADIUS / scale}" fill="#000" fill-opacity="0.45"/>))
    blurred = shape.gaussblur(16.0 / scale).resize(scale.to_f, kernel: :linear)
    [ blurred, pad ]
  end

  def rounded(image, radius)
    mask = svg(image.width, image.height, %(<rect width="#{image.width}" height="#{image.height}" rx="#{radius}" fill="#fff"/>))
    image.bandjoin(mask.extract_band(3))
  end

  def circle(image, size)
    mask = svg(size, size, %(<circle cx="#{size / 2.0}" cy="#{size / 2.0}" r="#{size / 2.0}" fill="#fff"/>))
    image.bandjoin(mask.extract_band(3))
  end

  def svg(width, height, body)
    Vips::Image.svgload_buffer(%(<svg xmlns="http://www.w3.org/2000/svg" width="#{width}" height="#{height}">#{body}</svg>))
  end

  # Three 8-bit sRGB bands, whatever the source was (grey, palette, with alpha).
  def srgb(image)
    image = image.colourspace(:srgb) unless image.interpretation == :srgb
    image = image.flatten if image.has_alpha?
    image.bands > 3 ? image.extract_band(0, n: 3) : image
  end

  def render(background, layers)
    base = Vips::Image.black(WIDTH, HEIGHT).new_from_image(rgb(background)).copy(interpretation: :srgb).cast(:uchar)
    images, xs, ys = layers.transpose
    card = base.composite(images, Array.new(images.size, :over), x: xs.map(&:round), y: ys.map(&:round))
    card = card.flatten(background: rgb(background)) if card.has_alpha?
    card.cast(:uchar).jpegsave_buffer(Q: 88, optimize_coding: true, keep: :none)
  end

  def rgb(hex) = Color.rgb_from_hex(hex)

  def mix(a, b, amount)
    a, b = rgb(a), rgb(b)
    "#%02x%02x%02x" % a.zip(b).map { |x, y| (x * amount + y * (1 - amount)).round }
  end
end
