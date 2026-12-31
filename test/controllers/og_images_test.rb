require "test_helper"
require "vips"

class OgImagesTest < ActionDispatch::IntegrationTest
  test "a theme's share card is a JPEG that may be cached publicly" do
    get theme_og_image_path("nujabes")

    assert_response :success
    assert_equal "image/jpeg", response.media_type
    assert_match "public", response.headers["Cache-Control"]
    assert response.headers["ETag"].present?
    assert_equal [ 1200, 630 ], Vips::Image.new_from_buffer(response.body, "").then { [ it.width, it.height ] }
  end

  test "an unchanged card answers 304 to a conditional request" do
    get theme_og_image_path("nujabes")
    get theme_og_image_path("nujabes"), headers: { "If-None-Match" => response.headers["ETag"] }

    assert_response :not_modified
  end

  test "an artist's share card, by any spelling of the login" do
    get artist_og_image_path("halmylyseas")

    assert_response :success
    assert_equal "image/jpeg", response.media_type
  end

  test "a collection's share card" do
    get collection_og_image_path("featured")

    assert_response :success
    assert_equal "image/jpeg", response.media_type
    assert_equal [ 1200, 630 ], Vips::Image.new_from_buffer(response.body, "").then { [ it.width, it.height ] }

    get collection_path("featured")
    assert_select "meta[property='og:image'][content*='/collections/featured/og.jpg?v=']"
  end

  test "the share card for /random" do
    get random_og_image_path

    assert_response :success
    assert_equal "image/jpeg", response.media_type
    assert_match "public", response.headers["Cache-Control"]
    assert_equal [ 1200, 630 ], Vips::Image.new_from_buffer(response.body, "").then { [ it.width, it.height ] }
  end

  test "every picture /stats offers is a 1600x900 PNG" do
    get stats_path
    assert_response :success
    images = css_select("[data-share-images-param]").flat_map { |button| JSON.parse(button["data-share-images-param"]) }
    assert_equal StatsImage::SERIES_SIZE, JSON.parse(css_select("[data-share-title-param=Stats]").first["data-share-images-param"]).size

    images.uniq.each do |image|
      get image["url"]
      assert_response :success, image["name"]
      assert_equal "image/png", response.media_type
      assert_match "public", response.headers["Cache-Control"]
      assert_equal [ 1600, 900 ], Vips::Image.new_from_buffer(response.body, "").then { [ it.width, it.height ] }
    end
  end

  test "a chart's picture follows its timeframe and lines, and ignores values it doesn't know" do
    etag = ->(**params) { get(stats_image_path("catalog-growth", **params)) && response.headers["ETag"] }
    all = etag.()

    assert_equal 4, [ all, etag.(timeframe: "1W"), etag.(lines: "10"), etag.(timeframe: "1W", lines: "10") ].uniq.size
    assert_equal all, etag.(timeframe: "2Y", lines: "00")
    get stats_image_path("no-such-chart")
    assert_response :not_found
    get stats_image_path("install-growth") # no install counts in the tests
    assert_response :not_found
  end

  test "crawlers that aren't modern browsers still get the card" do
    get theme_og_image_path("nujabes"), headers: { "User-Agent" => "facebookexternalhit/1.1" }

    assert_response :success
  end

  test "unknown themes and artists are a plain 404" do
    get theme_og_image_path("no-such-theme")
    assert_response :not_found

    get artist_og_image_path("no-such-artist")
    assert_response :not_found

    get collection_og_image_path("no-such-collection")
    assert_response :not_found
  end

  test "theme and artist pages point og:image at their cards" do
    get theme_path("nujabes")
    assert_select "meta[property='og:image'][content*='/themes/nujabes/og.jpg?v=']"
    assert_select "meta[property='og:image:type'][content='image/jpeg']"
    assert_select "meta[property='og:image:alt'][content=?]", "Nujabes by HalmyLyseas on an Omarchy desktop"

    get artist_path("HalmyLyseas")
    assert_select "meta[property='og:image'][content*='/artists/HalmyLyseas/og.jpg?v=']"
  end

  test "an incomplete share card is cached briefly with a distinct ETag" do
    original = OgImage.fetcher
    Rails.cache.clear
    get theme_og_image_path("nujabes")
    complete_etag = response.headers["ETag"]
    assert_match "max-age=86400", response.headers["Cache-Control"]

    OgImage.fetcher = ->(_url) { nil }
    Rails.cache.clear
    get theme_og_image_path("nujabes")
    assert_response :success
    assert_match "public", response.headers["Cache-Control"]
    assert_match "max-age=300", response.headers["Cache-Control"]
    assert_not_equal complete_etag, response.headers["ETag"]
  ensure
    OgImage.fetcher = original
    Rails.cache.clear
  end
end
