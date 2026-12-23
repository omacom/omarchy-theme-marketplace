require "test_helper"

class DesktopHelperTest < ActionView::TestCase
  include DesktopHelper

  test "markers become palette styles" do
    assert_equal %(a <span style="color:var(--p-red);font-weight:700">b</span> c), DesktopHelper.render_screen("a «red b»b«» c")
    assert_equal %(<span style="background:var(--p-yellow)"> </span>), DesktopHelper.render_screen("«on-yellow» ")
    assert_equal %(<span style="color:color-mix(in srgb,var(--p-cyan) 30%,var(--p-blue))">x</span>), DesktopHelper.render_screen("«cyan/blue:30»x")
  end

  test "text is escaped, the slug too" do
    assert_equal "&lt;theme-name&gt;", DesktopHelper.render_screen("<theme-name>")
    screen = terminal_screen(:shell, slug: "<b>")
    assert_includes screen, "omarchy theme set &lt;b&gt;"
    refute_includes screen, "%{slug}"
  end

  test "screens fit the terminal and use only colors every theme gets" do
    palette = PaletteHelper::REQUIRED + PaletteHelper::DERIVED.keys.map { |key| key.tr("_", "-") }
    DesktopHelper::SCREENS.each do |name|
      text = Rails.root.join("data/desktop/#{name}.txt").read
      lines = text.gsub(DesktopHelper::MARKER, "").lines(chomp: true)
      assert_operator lines.size, :<=, 25, name
      assert_operator lines.map(&:size).max, :<=, 103, name
      assert_equal [ 103 ], lines.map(&:size).uniq, "btop's boxes line up" if name == :btop
      used = text.scan(DesktopHelper::MARKER).flatten.flat_map(&:split).without("b", "i", "u")
      assert_empty used.flat_map { |token| token.delete_prefix("on-").sub(/:\d+\z/, "").split("/") }.uniq - palette, name
    end
  end
end
