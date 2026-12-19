require "test_helper"

class CollectionTest < ActiveSupport::TestCase
  WINTER = { "slug" => "winter", "title" => "Winter collection", "description" => "Snow and frost.",
             "from" => "12-01", "until" => "01-05", "themes" => %w[snow no-such-theme frost snow] }.freeze
  SPRING = WINTER.merge("slug" => "spring", "title" => "Spring collection", "from" => "03-20", "until" => "04-30").freeze

  setup do
    @catalog = Catalog.new(Catalog.snapshot.merge("collections" => [ WINTER, SPRING, WINTER.merge("slug" => "empty", "themes" => %w[no-such-theme]) ]))
    @winter = @catalog.find_collection("winter")
  end

  test "holds the listed themes in the curator's order" do
    assert_equal %w[snow frost], @winter.themes.map(&:slug)
    assert_equal "Winter collection", @winter.title
    assert_equal "December 1 to January 5", @winter.window
  end

  test "a collection with no listed theme is left out" do
    assert_equal %w[winter spring], @catalog.collections.map(&:slug)
    assert_nil @catalog.find_collection("empty")
  end

  test "is in season from its first day to its last, over New Year" do
    assert @winter.active?(Date.new(2026, 12, 1))
    assert @winter.active?(Date.new(2026, 12, 31))
    assert @winter.active?(Date.new(2027, 1, 5))
    refute @winter.active?(Date.new(2027, 1, 6))
    refute @winter.active?(Date.new(2026, 11, 30))

    spring = @catalog.find_collection("spring")
    assert spring.active?(Date.new(2027, 3, 20))
    assert spring.active?(Date.new(2027, 4, 30))
    refute spring.active?(Date.new(2027, 5, 1))
    refute spring.active?(Date.new(2026, 12, 19))
  end

  test "the catalog names the collections in season on a day" do
    assert_equal %w[winter], @catalog.collections_on(Date.new(2026, 12, 19)).map(&:slug)
    assert_empty @catalog.collections_on(Date.new(2026, 7, 1))
  end

  test "a catalog without collections has none" do
    assert_empty Catalog.new(Catalog.snapshot.except("collections")).collections
  end
end
