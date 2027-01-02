require "socket"
require "test_helper"
require "vips"

class OgImageTest < ActiveSupport::TestCase
  setup { @catalog = Catalog.new(Catalog.snapshot) }

  def jpeg(bytes)
    Vips::Image.new_from_buffer(bytes, "")
  end

  test "a theme card is a 1200x630 JPEG in the theme's own background color" do
    theme = @catalog.find!("nujabes")
    card = OgImage.new
    image = jpeg(card.theme_card(theme))

    assert_equal [ 1200, 630 ], [ image.width, image.height ]
    assert_equal "jpegload_buffer", image.get("vips-loader")
    assert card.complete?
    expected = theme.background.delete_prefix("#").scan(/../).map { |c| c.to_i(16) }
    image.getpoint(4, 4).zip(expected).each { |got, want| assert_in_delta want, got, 6 }
  end

  test "an artist card shows the artist's themes" do
    themes = @catalog.by_artist("OldJobobo")
    card = OgImage.new
    image = jpeg(card.artist_card("OldJobobo", themes))

    assert_equal [ 1200, 630 ], [ image.width, image.height ]
    assert card.complete?
    assert_equal 3, OgImage.card_themes(themes).size
  end

  test "a collection card shows its first themes, and its key follows them" do
    collection = @catalog.find_collection("featured")
    card = OgImage.new
    image = jpeg(card.collection_card(collection))

    assert_equal [ 1200, 630 ], [ image.width, image.height ]
    assert card.complete?
    reordered = Collection.new({ "slug" => "featured", "title" => "Featured", "themes" => collection.themes.map(&:slug).reverse }, @catalog.themes.index_by(&:slug))
    assert_not_equal OgImage.collection_key(collection), OgImage.collection_key(reordered)
  end

  test "a card still draws when its pictures can't be fetched, and says so" do
    OgImage.fetcher = ->(_url) { nil }
    theme_card = OgImage.new
    artist_card = OgImage.new

    assert_equal 1200, jpeg(theme_card.theme_card(@catalog.find!("nujabes"))).width
    assert_equal 1200, jpeg(artist_card.artist_card("HalmyLyseas", @catalog.by_artist("HalmyLyseas"))).width
    assert_not theme_card.complete?
    assert_not artist_card.complete?
  end

  test "a picture that isn't an image is drawn around like a missing one" do
    OgImage.fetcher = ->(_url) { "<html>not an image</html>" }
    card = OgImage.new

    assert_equal 1200, jpeg(card.theme_card(@catalog.find!("nujabes"))).width
    assert_not card.complete?
  end

  test "long names shrink to fit rather than run off the card" do
    theme = @catalog.themes.max_by { |t| t.name.size }

    assert_equal 1200, jpeg(OgImage.new.theme_card(theme)).width
  end

  test "names leave out characters the card's font lacks" do
    name = ->(string) { OgImage.card_name(Theme.new("slug" => "a-slug", "name" => string)) }
    assert_equal "Frost Echo", name.("Frost Echo (寒星雪偶)")
    assert_equal "Kiri-kage (Kirikage no Banpei)", name.("Kiri-kage 霧影の番兵 (Kirikage no Banpei)")
    assert_equal "Crème Brûlée (dark)", name.("Crème Brûlée (dark)")
    assert_equal "a-slug", name.("霧影")
  end

  test "keys change with what the card shows" do
    data = Catalog.snapshot["themes"].find { |t| t["slug"] == "nujabes" }
    theme = Theme.new(data)
    pushed = Theme.new(data.merge("preview" => data["preview"].merge("src" => "https://example.test/new.webp")))

    assert_equal OgImage.theme_key(theme), OgImage.theme_key(Theme.new(data))
    assert_not_equal OgImage.theme_key(theme), OgImage.theme_key(pushed)
    themes = @catalog.by_artist("OldJobobo")
    assert_not_equal OgImage.artist_key("OldJobobo", themes), OgImage.artist_key("OldJobobo", themes.first(2))
  end

  test "fetch rejects non-HTTP schemes, empty hosts, and oversized responses while streaming" do
    assert_nil OgImage.fetch("file:///etc/passwd")
    assert_nil OgImage.fetch("http:///no-host")

    with_http_response("HTTP/1.1 200 OK\r\nContent-Length: #{OgImage::MAX_BYTES + 1}\r\nConnection: close\r\n\r\n") do |url|
      assert_nil OgImage.fetch(url)
    end

    with_http_response("HTTP/1.1 302 Found\r\nLocation: file:///etc/passwd\r\nConnection: close\r\n\r\n") do |url|
      assert_nil OgImage.fetch(url)
    end

    with_http_response("HTTP/1.1 200 OK\r\nContent-Length: 4\r\nConnection: close\r\n\r\nPNG!") do |url|
      assert_equal "PNG!", OgImage.fetch(url)
    end
  end

  private

  def with_http_response(raw)
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    thread = Thread.new do
      client = server.accept
      loop { break if (line = client.gets).nil? || line == "\r\n" }
      client.write(raw)
      client.close
    rescue IOError, Errno::EPIPE, Errno::ECONNRESET
      nil
    end
    yield "http://127.0.0.1:#{port}/preview.png"
  ensure
    server&.close
    thread&.join(1)
  end
end
