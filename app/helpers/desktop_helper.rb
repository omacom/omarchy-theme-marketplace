# The terminal screens of the theme page's desktop mock (themes/_previews). data/desktop/*.txt are
# real screens of Neovim, btop and bash in Omarchy at 103x25, with each color replaced by the
# palette key it came from, so any theme can be put in. A marker styles the text up to the next one:
#
#   «red»        palette color (--p-red)          «red b i u»  bold, italic, underlined
#   «on-yellow»  background color                 «cyan/blue:30»  30% cyan, the rest blue
#   «»           back to plain text               %{slug}      the theme's slug
#
# Characters outside ASCII come from the omarchy-mock font: run script/build_desktop_font.py after
# adding one.
module DesktopHelper
  SCREENS = %i[nvim btop shell].freeze
  MARKER = /«([^»]*)»/

  def self.screen_html(name)
    @screens ||= SCREENS.to_h { |screen| [ screen, render_screen(Rails.root.join("data/desktop/#{screen}.txt").read.chomp) ] }.freeze
    @screens.fetch(name)
  end

  def self.render_screen(text)
    plain, *styled = text.split(MARKER, -1)
    styled.each_slice(2).reduce(ERB::Util.html_escape(plain).to_str) do |html, (marker, run)|
      run = ERB::Util.html_escape(run).to_str
      css = marker_css(marker)
      html + (css.empty? || run.empty? ? run : %(<span style="#{css}">#{run}</span>))
    end
  end

  def self.marker_css(marker)
    marker.split.map { |token|
      case token
      when "b" then "font-weight:700"
      when "i" then "font-style:italic"
      when "u" then "text-decoration:underline"
      when /\Aon-(.+)/ then "background:#{color_css($1)}"
      else "color:#{color_css(token)}"
      end
    }.join(";")
  end

  def self.color_css(token)
    first, second, share = token.split(%r{[/:]})
    second ? "color-mix(in srgb,var(--p-#{first}) #{Integer(share)}%,var(--p-#{second}))" : "var(--p-#{first})"
  end

  # The mock is decoration drawn from constant files; the slug is the only value put in, escaped.
  def terminal_screen(name, slug: "")
    DesktopHelper.screen_html(name).gsub("%{slug}") { ERB::Util.html_escape(slug) }.html_safe
  end
end
