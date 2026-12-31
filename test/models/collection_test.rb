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
  end

  test "names its curator when the catalog does" do
    assert_nil @winter.curator
    catalog = Catalog.new(Catalog.snapshot.merge("collections" => [ WINTER.merge("curator" => "OldJobobo") ]))
    assert_equal "OldJobobo", catalog.find_collection("winter").curator
  end

  test "shuffles the same way for everyone until the next turn" do
    slugs = Catalog.new(Catalog.snapshot).themes.first(7).map(&:slug)
    seven = Catalog.new(Catalog.snapshot.merge("collections" => [ WINTER.merge("themes" => slugs) ])).find_collection("winter")
    start = Time.utc(2026, 12, 19, 12)
    order = ->(time) { seven.shuffled(time).map(&:slug) }

    assert_equal order.(start), order.(start + Collection::SHUFFLE_EVERY - 1)
    orders = 20.times.map { |n| order.(start + n * Collection::SHUFFLE_EVERY) }
    assert_operator orders.uniq.size, :>, 10
    assert_operator orders.map(&:first).uniq.size, :>, 3
    orders.each { |o| assert_equal slugs.sort, o.sort }
    assert_equal slugs, seven.themes.map(&:slug)
  end

  test "a collection with no listed theme is left out" do
    assert_equal %w[featured winter spring], @catalog.collections.map(&:slug)
    assert_nil @catalog.find_collection("empty")
  end

  test "is in season from its first day to its last, over New Year" do
    assert @winter.seasonal?
    assert @winter.in_season?(Date.new(2026, 12, 1))
    assert @winter.in_season?(Date.new(2026, 12, 31))
    assert @winter.in_season?(Date.new(2027, 1, 5))
    refute @winter.in_season?(Date.new(2027, 1, 6))
    refute @winter.in_season?(Date.new(2026, 11, 30))

    spring = @catalog.find_collection("spring")
    assert spring.on_home?(Date.new(2027, 3, 20))
    assert spring.on_home?(Date.new(2027, 4, 30))
    refute spring.on_home?(Date.new(2027, 5, 1))
    refute spring.on_home?(Date.new(2026, 12, 19))
  end

  test "a collection without dates is permanent, and on the home page only when set to be" do
    catalog = Catalog.new(Catalog.snapshot.merge("collections" => [
      WINTER.except("from", "until").merge("slug" => "light"),
      WINTER.except("from", "until").merge("slug" => "minimal", "home" => true) ]))
    light, minimal = catalog.find_collection("light"), catalog.find_collection("minimal")
    refute light.seasonal?
    refute light.on_home?(Date.new(2026, 12, 19))
    assert minimal.on_home?(Date.new(2026, 7, 1))
    assert_includes catalog.collections, light
  end

  test "the catalog names the collections on the home page on a day, in the curators' order" do
    assert_equal %w[featured winter], @catalog.home_collections(Date.new(2026, 12, 19)).map(&:slug)
    assert_equal %w[featured], @catalog.home_collections(Date.new(2026, 7, 1)).map(&:slug)
  end

  test "featured is a collection: the catalog's own, or one gathered from the themes marked featured" do
    marked = Catalog.snapshot["themes"].select { |t| t["featured"] }.map { |t| t["slug"] }
    gathered = Catalog.new(Catalog.snapshot.except("collections")).find_collection("featured")
    assert_equal marked.sort, gathered.themes.map(&:slug).sort
    assert gathered.on_home?

    own = Catalog.new(Catalog.snapshot.merge("collections" => [ WINTER.except("from", "until").merge("slug" => "featured", "title" => "Featured") ]))
    assert_equal %w[snow frost], own.find_collection("featured").themes.map(&:slug)
    assert_equal 1, own.collections.size
  end
end
