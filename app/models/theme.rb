# One entry of the published catalog (see omacom/omarchy-theme-registry, packages/schema).
# Plain value object: the catalog is read-only on the site side.
class Theme
  # Entries seeded from omarchy.org on this date are not "new" — only later submissions are.
  IMPORT_DATE = Date.new(2026, 9, 7)
  NEW_FOR_DAYS = 7

  HUE_LABELS = {
    "blue" => "Blue", "green" => "Green", "purple" => "Purple", "orange" => "Orange",
    "pink" => "Pink", "teal" => "Teal", "gray" => "Gray", "red" => "Red", "yellow" => "Yellow"
  }.freeze

  # Notes shown on the theme page. Only what changes the experience for someone installing the
  # theme; what a marketplace install does or does not check out is artist information and stays
  # in the registry's validation report. BACKGROUND_HEAVY (one wallpaper over 8 MB) is left out for
  # that reason: BACKGROUNDS_LARGE (the folder over 25 MB) is what makes an install slow. So are
  # PREVIEW_ASPECT, NO_README and NO_LICENSE_FILE: they say nothing about the installed theme.
  # VSCODE_JSON_INVALID too: Omarchy never stages vscode.json from a theme installed from a repo.
  WARNING_LABELS = {
    "MODE_UNDECLARED" => "Light/dark mode is not declared in colors.toml",
    "MODE_CONFLICT" => "Conflicting light/dark mode declarations",
    "MODE_LUMINANCE" => "Declared mode does not match the background color",
    "PALETTE_LEGACY" => "Palette derived from a legacy alacritty.toml",
    "PALETTE_PARTIAL" => "Palette is missing optional colors",
    "PALETTE_BAD_VALUE" => "Some optional palette values are not valid colors",
    "BACKGROUNDS_NONE" => "No wallpapers included",
    "BACKGROUNDS_LARGE" => "Wallpapers are large (slow install)",
    "BACKGROUND_VIDEO" => "Includes video wallpapers",
    "BACKGROUND_FILENAME" => "Wallpaper filenames contain spaces or unusual characters",
    "BACKGROUND_COMPANION_ORPHAN" => "Some intro or loop videos have no matching wallpaper"
  }.freeze

  ATTRS = %i[slug name repo artist description license mode modes hue colors generation ignored_on_install
             backgrounds preview commit pushed_at stars added_at tags featured warnings findings archived
             install name_downcase search_haystack omarchy_min palette_file].freeze

  attr_reader(*ATTRS)

  # The parts of the desktop a theme can bring beyond colors and wallpapers (the catalog's `pieces`),
  # in the words the theme page uses. One the site does not know yet is left out.
  Piece = Data.define(:icon, :name, :detail)
  PIECES = {
    "windows" => Piece.new(:window, "Windows", "Titlebars, frames"),
    "bar" => Piece.new(:dock, "Bar", "Layout, dock"),
    "desktop" => Piece.new(:computer, "Desktop", "Icons, widgets"),
    "lock" => Piece.new(:lock, "Lock screen", "Layout, widgets"),
    "icons" => Piece.new(:apps, "Icons", "App icons"),
    "cursors" => Piece.new(:cursor, "Cursors", "Pointer set"),
    "fonts" => Piece.new(:font, "Fonts", "Lettering"),
    "screensaver" => Piece.new(:screen, "Screensaver", "Shader or movie"),
    "splash" => Piece.new(:power, "Splash", "Unlock, shutdown"),
    "sound" => Piece.new(:volume, "Sound", "Plays at login")
  }.freeze

  def initialize(data)
    data = data.to_h.transform_keys(&:to_s)
    @slug = data["slug"]
    @name = data["name"]
    @repo = data["repo"]
    @artist = data.fetch("author", {}).transform_keys(&:to_s) # catalog field is "author"; the site calls them artists
    @description = data["description"]
    @license = data["license"]
    @mode = data["mode"]
    @modes = (Array(data["modes"]).presence || [ @mode ]).compact.freeze
    @hue = data["hue"]
    @colors = data.fetch("colors", {}).transform_keys(&:to_s)
    @generation = data["generation"]
    @supertheme = data["supertheme"] == true
    @pieces = Array(data["pieces"]).freeze
    @omarchy_min = data["omarchy_min"].presence
    @palette_file = Array(data["installed_files"]).include?("theme.toml") ? "theme.toml" : "colors.toml"
    @ignored_on_install = Array(data["ignored_on_install"])
    @backgrounds = data.fetch("backgrounds", {}).transform_keys(&:to_s)
    @preview = data.fetch("preview", {}).transform_keys(&:to_s)
    @commit = data["commit"]
    @pushed_at = parse_time(data["pushed_at"])
    @stars = data["stars"].to_i
    @added_at = parse_date(data["added_at"])
    @tags = Array(data["tags"])
    @featured = data["featured"] == true
    @warnings = Array(data["warnings"])
    @findings = Array(data["findings"]).filter_map { |f| f.is_a?(Hash) ? f.transform_keys(&:to_s).freeze : nil }.freeze
    @archived = data["archived"] == true
    @install = data["install"]
    @name_downcase = @name.to_s.downcase.freeze
    @search_haystack = [ @name, artist_login, @tags.join(" "), @description, @modes.join(" "), @hue, ("supertheme" if @supertheme) ].compact.join(" ").downcase.freeze
    @oklab = @colors.filter_map { |k, v| (hex = Color.normalize(v)) && [ k, Color.oklab(hex) ] }.to_h.freeze
  end

  def to_param = slug
  def artist_login = artist["login"]
  def artist_url = artist["url"]
  def image = preview["src"]
  def thumb = preview["thumb"]
  def placeholder = preview["placeholder"]
  def featured? = featured
  def archived? = @archived

  # At least one wallpaper is a video (the catalog's backgrounds.has_video).
  def video? = backgrounds["has_video"] == true

  # A `theme.toml` that changes more of the desktop than its colors. The registry decides.
  def supertheme? = @supertheme

  # What it brings beyond colors and wallpapers, supertheme or not.
  def pieces = @pieces.filter_map { |piece| PIECES[piece] }

  # "Omarchy v4.7+" for a theme that does not work on every Omarchy the marketplace covers.
  def omarchy_label = omarchy_min && "Omarchy v#{omarchy_min.sub(/\A(\d+\.\d+)\.0\z/, "\\1")}+"

  # The mode it starts in; `modes` has every one it comes in, that one first.
  def dark? = mode == "dark"
  def light? = mode == "light"
  def accent = colors["accent"]
  def background = colors["background"]
  def foreground = colors["foreground"]
  def hue_label = HUE_LABELS.fetch(hue, hue.to_s.capitalize)
  def short_commit = commit.to_s[0, 7]

  # Listed within the last NEW_FOR_DAYS. Which of these carry the "New" badge is Catalog#new?.
  def recently_added?
    added_at.present? && added_at > IMPORT_DATE && added_at >= Date.current - NEW_FOR_DAYS
  end

  def warning_labels
    warnings.map { |w| WARNING_LABELS[w] }.compact.uniq
  end

  # User-facing warnings enriched with specific file paths/details when the catalog includes `findings`.
  def detailed_warnings
    by_code = findings.group_by { |f| f["code"] }
    list = warnings.filter_map { |code|
      label = WARNING_LABELS[code] or next
      paths = Array(by_code[code]).filter_map { |f| f["path"].presence }.uniq
      { code: code, label: label, detail: paths.presence&.join(", ") }
    }.uniq { |w| w[:code] }
    list.unshift({ code: "OMARCHY_MIN", label: "Needs #{omarchy_label}", detail: nil }) if omarchy_min
    list << { code: "REPO_ARCHIVED", label: "Upstream repository is archived", detail: nil } if archived?
    list
  end

  PALETTE_ROWS = [
    %w[accent background foreground],
    %w[red yellow green cyan blue magenta],
    %w[bright_red bright_yellow bright_green bright_cyan bright_blue bright_magenta]
  ].freeze

  # Palette as displayed: accent/background/foreground, the six base colors, their bright
  # variants. Surfaces and extras (orange, brown, selection, muted…) are left out.
  def palette_rows
    PALETTE_ROWS.map { |row| row.filter_map { |k| colors[k] && [ k, colors[k] ] } }.reject(&:empty?)
  end

  def palette = palette_rows.flatten(1)

  # The nine colors every theme has, as hex, for the thin palette bar on a card. Anything that
  # is not a hex color is left out (the values come from an external catalog).
  STRIP_COLORS = %w[background foreground accent red yellow green cyan blue magenta].freeze

  def palette_strip = STRIP_COLORS.filter_map { |k| Color.normalize(colors[k]) }

  # The colors that make a theme look the way it does, for color search: accent and background
  # count fully, the terminal colors and foreground a little less.
  MAIN_COLORS = %w[accent background].freeze
  SUPPORTING_COLORS = %w[foreground red yellow green cyan blue magenta].freeze
  SUPPORTING_PENALTY = 0.04

  # How far this theme's closest color is from `target` (an OKLab triple).
  def color_distance(target)
    main = MAIN_COLORS.filter_map { |k| @oklab[k] && Color.distance(@oklab[k], target) }
    supporting = SUPPORTING_COLORS.filter_map { |k| @oklab[k] && Color.distance(@oklab[k], target) + SUPPORTING_PENALTY }
    (main + supporting).min || Float::INFINITY
  end

  # How different two palettes look, key by key, weighted towards what fills the screen.
  PALETTE_WEIGHTS = {
    "background" => 3, "accent" => 2, "foreground" => 1,
    "red" => 0.5, "yellow" => 0.5, "green" => 0.5, "cyan" => 0.5, "blue" => 0.5, "magenta" => 0.5
  }.freeze

  def palette_distance(other)
    total = weight = 0.0
    PALETTE_WEIGHTS.each do |key, w|
      mine, theirs = @oklab[key], other.oklab[key]
      next unless mine && theirs
      total += w * Color.distance(mine, theirs)
      weight += w
    end
    weight.zero? ? Float::INFINITY : total / weight
  end

  def oklab = @oklab

  # TEMPORARY: the command the theme page shows. Released Omarchy installs a theme only from its git
  # URL; `install` (the catalog's `omarchy theme install <slug>`) needs the marketplace-aware
  # omarchy-theme-install that hasn't shipped yet. Once it has, show `install` again and drop this,
  # and restore the guide's "Install, update, and remove" section (guide/pages/index.md) from
  # before this change: the `<name>` command, the `omarchy theme browse` line, the sentence on
  # installing the validated commit, and updates moving to the newest validated commit.
  def install_command = "omarchy theme install #{repo}"

  def commit_url = "#{repo}/commit/#{commit}"
  def issues_url = "#{repo}/issues"

  private

  def parse_time(value)
    value.present? ? Time.iso8601(value.to_s) : nil
  rescue ArgumentError
    nil
  end

  def parse_date(value)
    value.present? ? Date.iso8601(value.to_s) : nil
  rescue ArgumentError
    nil
  end
end
