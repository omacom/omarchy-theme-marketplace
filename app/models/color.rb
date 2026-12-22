# Perceptual color maths for palette search, in OKLab (Björn Ottosson): the straight-line distance
# between two colors tracks how different they look. About 0.02 is the smallest visible step.
module Color
  HEX = /\A#?(\h{6})\z/
  HEX_SEARCH = /\A#(\h{6}|\h{3})\z/
  MIN_CONTRAST = 3.0

  module_function

  # "#rrggbb" (or "rrggbb") → "#rrggbb" lowercased, or nil.
  def normalize(input)
    (m = HEX.match(input.to_s.strip)) && "##{m[1].downcase}"
  end

  # "#rrggbb" or "#rgb" (leading # required so words like "red" aren't hex) → "#rrggbb", or nil.
  def parse_search_hex(input)
    m = HEX_SEARCH.match(input.to_s.strip) or return nil
    digits = m[1].downcase
    digits = digits.chars.map { |c| c * 2 }.join if digits.size == 3
    "##{digits}"
  end

  # Parse #rgb/#rgba/#rrggbb/#rrggbbaa → [r, g, b] (0..255).
  def rgb_from_hex(hex)
    digits = hex.to_s.delete_prefix("#")
    digits = digits.chars.map { |c| c * 2 }.join if digits.size <= 4
    digits[0, 6].scan(/../).map(&:hex)
  end

  def hex_from_rgb(rgb)
    "#" + rgb.map { |c| c.round.clamp(0, 255).to_s(16).rjust(2, "0") }.join
  end

  def luminance(rgb)
    r, g, b = rgb.map { |c| linear(c / 255.0) }
    0.2126 * r + 0.7152 * g + 0.0722 * b
  end

  def contrast(a, b)
    la, lb = luminance(a), luminance(b)
    la, lb = lb, la if lb > la
    (la + 0.05) / (lb + 0.05)
  end

  def ensure_contrast(rgb, background, towards, min_contrast: MIN_CONTRAST)
    (0..20).each do |i|
      mixed = rgb.zip(towards).map { |c, t| c + (t - c) * i / 20.0 }
      return mixed if contrast(mixed, background) >= min_contrast
    end
    towards
  end

  def on_color(rgb)
    contrast(rgb, [ 255, 255, 255 ]) >= contrast(rgb, [ 10, 10, 10 ]) ? "#fafafa" : "#0a0a0a"
  end

  # "#rrggbb" → frozen [L, a, b].
  def oklab(hex)
    r, g, b = hex.delete_prefix("#").scan(/../).map { |c| linear(c.to_i(16) / 255.0) }
    l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    [
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    ].freeze
  end

  def distance(p, q)
    Math.sqrt((p[0] - q[0])**2 + (p[1] - q[1])**2 + (p[2] - q[2])**2)
  end

  def linear(c) = c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4
end
