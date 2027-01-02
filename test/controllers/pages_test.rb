require "test_helper"

class PagesTest < ActionDispatch::IntegrationTest
  test "home renders the gallery from the catalog" do
    get root_path
    assert_response :success
    assert_select "body[style]", count: 0
    assert_select "h1, p", /Community Themes/
    assert_select "turbo-frame#gallery"
    assert_select "[data-slot=card]", minimum: 1
    assert_select "[data-slot=card] span[title='GitHub stars']", minimum: 1
    assert_select "[data-slot=card] a[title='GitHub stars']", count: 0
    assert_select "[data-slot=card] span[title='Dark theme']", count: 0
    assert_select "[data-slot=card] span[title='Light theme']", count: 0
    assert_select "footer"
    assert_select "header nav a", text: "Guide", count: 0
    assert_select "header a[href=?]", guide_path, text: /\ASubmit a theme\b/
    assert_select "#submit", count: 0
  end

  test "home shows a top artists leaderboard in the stats section" do
    get root_path
    assert_response :success
    assert_select "#figures" do
      assert_select "[data-slot=card]", minimum: 1
      assert_select "[role=tab]#top-artists-installs-tab", count: 0
      assert_select "[role=tab]#top-artists-stars-tab[aria-selected=true]"
      assert_select "[role=tab]#top-artists-themes-tab"
      assert_select "ol li", minimum: 1
      assert_select "ol li:first-of-type a[href=?]", artist_path(top_artist)
      assert_select "[data-slot=card-action] a[href=?]", artists_path, text: "All artists"
    end
  end

  test "home top artists leaderboard includes Installs tab when metrics are available" do
    artist = Catalog.new(Catalog.snapshot).artist_stats.min_by { |a| a[:stars] }
    target_slug = artist[:slugs].first
    original = Metrics.method(:current)
    Metrics.define_singleton_method(:current) do
      Metrics.new("generated_at" => "2026-12-22T18:00:00Z", "themes" => { target_slug => { "total" => 77, "week" => 10, "month" => 25 } })
    end

    get root_path
    assert_response :success
    assert_select "#figures" do
      assert_select "[role=tab]", count: 3
      assert_select "[role=tab]#top-artists-installs-tab[aria-selected=true]"
      assert_select "[role=tab]#top-artists-stars-tab[aria-selected=false]"
      assert_select "[role=tab]#top-artists-themes-tab[aria-selected=false]"
      assert_select "#top-artists-installs-panel li:first-of-type a[href=?]", artist_path(artist[:login])
      assert_select "#top-artists-installs-panel li:first-of-type span[title='Installs across their themes']", text: /77/
    end
  ensure
    Metrics.define_singleton_method(:current, original)
  end

  test "stats shows the figures and catalog growth without install counts" do
    get stats_path
    assert_response :success
    assert_select "h1", "Stats"
    assert_select "#catalog-growth path[data-line]", count: 2
    assert_select "#catalog-growth li button[aria-pressed=true]", count: 2
    assert_select "#catalog-growth li button:first-of-type span", text: ActiveSupport::NumberHelper.number_to_delimited(Catalog.new(Catalog.snapshot).size)
    assert_select "#install-growth, #top-themes-installs", count: 0
    assert_select "#top-themes-stars li", count: Stats::TOP
  end

  test "stats shows installs over time when the feed has daily counts" do
    original = Metrics.method(:current)
    Metrics.define_singleton_method(:current) do
      Metrics.new("generated_at" => "2026-12-24T18:00:00Z", "themes" => { "nujabes" => { "total" => 1234, "week" => 10, "month" => 25 } },
        "days" => { "2026-12-23" => 1200, "2026-12-24" => 34 })
    end

    get stats_path
    assert_response :success
    assert_select "#install-growth" do
      assert_select "path[data-line]", count: 1
      assert_select "li button", count: 0
      assert_select "[aria-label=Timeframe] button", count: 6
      assert_select "[aria-label=Timeframe] button[aria-pressed=true]", text: "ALL"
      assert_select "li span", text: "1,234"
    end
    assert_select "#top-themes-installs li:first-of-type a[href=?]", theme_path("nujabes")
  ensure
    Metrics.define_singleton_method(:current, original)
  end

  test "home filters, searches and pages via params" do
    get root_path(mode: "light", hue: "blue")
    assert_response :success
    assert_select "#gallery-facets a[aria-current=true]", text: /Light/
    assert_select "#gallery-facets a[aria-current=true]", text: /Blue/
    assert_select "#gallery-facets a:not([aria-current])[href*='mode=dark']", text: /Dark/
    assert_select "#gallery-facets a", text: "Clear all"

    get root_path(q: "nujabes")
    assert_response :success
    assert_select "#gallery a[href=?]", theme_path("nujabes")
    assert_select "#gallery-facets a[aria-label=?]", "Remove search “nujabes”"

    get root_path(q: "nujabse")
    assert_response :success
    assert_select "#gallery a[href*='q=nujabes']", text: "nujabes"

    get root_path(page: 2)
    assert_response :success
    assert_select "#gallery [data-slot=card]", count: 48
    assert_select "#gallery a[href*='page=3']", text: "Load more"
  end

  test "home, theme pages and the guide point at the Theme Marketplace plugin" do
    plugin_url = Rails.configuration.x.plugin_url
    command = Rails.configuration.x.plugin_install_command

    get root_path
    assert_response :success
    assert_select "#plugin" do
      assert_select "code", text: command
      assert_select "button[data-copy-text-value=?]", command
      assert_select "a[href=?]", plugin_url, text: /View plugin/
    end

    get theme_path("nujabes")
    assert_response :success
    assert_select "[data-theme-hero] a[href=?]", plugin_url, text: "Theme Marketplace plugin"

    get guide_path
    assert_response :success
    assert_select "a[href=?]", plugin_url
    assert_select "code", text: command
  end

  test "a theme page offers its README badges, and the guide explains them" do
    get theme_path("nujabes")
    assert_response :success
    %w[badge-logo.svg badge.svg].each do |file|
      assert Rails.root.join("public", file).exist?
      assert_select "img[src='/#{file}']"
      assert_select "button[title='Copy Markdown'][aria-label^='Copy Markdown for'][data-copy-text-value=?]",
                    "[![Listed on Omarchy Theme Marketplace](http://www.example.com/#{file})](http://www.example.com/themes/nujabes)"
    end

    get guide_path
    assert_response :success
    assert_select "#add-a-badge-to-your-readme"
    assert_select "article img[src^='/badge']", count: 2
  end

  test "home shows the featured themes above the gallery" do
    # Out of season, so Featured is alone and does not rotate, whatever the snapshot's collections.
    with_collections do
      travel_to Date.new(2026, 7, 1) do
        get root_path
        assert_response :success
        assert_select "section[aria-labelledby=featured-heading] [data-slot=card]", count: [ Catalog.current.find_collection("featured").size, 3 ].min
        assert_select "#gallery [data-slot=card]", count: 24
        assert_select "#gallery-search[name=q]"
      end
    end
  end

  test "home rotates featured with a collection that is in season" do
    with_collections do
      travel_to Date.new(2026, 12, 19) do
        get root_path
        assert_response :success
        assert_select "section[data-controller=rotation] [role=tab]", count: 2
        assert_select "[role=tab][aria-selected=true]", text: /Featured/
        assert_select "[role=tab][aria-selected=false]", text: /Winter collection/
        assert_select "#collection-featured-panel:not([hidden]) [data-slot=card]", count: 3
        # Seven themes: two whole groups of three are in the page, the second one hidden.
        assert_select "#collection-winter-panel[hidden][inert] [data-slot=card]", count: 6
        assert_select "#collection-winter-panel li[hidden]", count: 3
        assert_select "a[href=?][hidden]", collection_path("winter"), text: "Browse collection"
      end
    end
  end

  test "home shows only featured when no collection is in season" do
    with_collections do
      travel_to Date.new(2026, 7, 1) do
        get root_path
        assert_response :success
        assert_select "[data-controller=rotation]", count: 0
        assert_select "section[aria-labelledby=featured-heading] [role=tab]", count: 0
        assert_select "h2#featured-heading", text: "Featured"
        assert_select "a[href=?]", collection_path("winter"), count: 0
      end
    end
  end

  test "a collection has its own page all year" do
    with_collections do
      travel_to Date.new(2026, 7, 1) do
        get collection_path("winter")
        assert_response :success
        assert_select "h1", text: "Winter collection"
        assert_select "[data-slot=card]", count: 7
        assert_select "link[rel=canonical][href=?]", collection_url("winter")
        assert_select "nav[aria-label=Breadcrumb] a[href=?]", collections_path, text: "Collections"
        assert_select "nav[aria-label=Breadcrumb] span.text-foreground", text: "Winter"

        get collections_path
        assert_response :success
        assert_select "h1", text: "Collections"
        assert_select "header > div:not([popover]) nav[aria-label=Main] a", text: /Themes|Collections|Artists/, count: 3
        assert_select "header #site-menu[popover] a[href=?][aria-current=page]", collections_path
        assert_select "header button[popovertarget=site-menu]"
        assert_select "[data-slot=card] a[href=?]", collection_path("winter"), text: "Winter collection"
        assert_select "[data-slot=card] a[href=?]", collection_path("featured"), text: "Featured"

        get sitemap_path
        assert_includes response.body, collection_url("winter")
        assert_includes response.body, "<loc>#{collections_url}</loc>"
      end
    end

    get collection_path("no-such-collection")
    assert_response :not_found
    get collection_path("featured")
    assert_response :success
    assert_select "h1", text: "Featured"
  end

  test "a collection credits its curator, linked to their artist page or to GitHub" do
    artist = Catalog.new(Catalog.snapshot).themes.first.artist_login
    { artist => artist_path(artist), "no-themes-here" => "https://github.com/no-themes-here" }.each do |login, href|
      with_collections(curator: login) do
        get collection_path("winter")
        assert_select "p", text: "Curated by #{login}"
        assert_select "p a[href=?]", href, text: login
        get collections_path
        assert_select "[data-slot=card] p", text: "Curated by #{login}", count: 1
      end
    end

    with_collections do
      [ collection_path("winter"), collections_path ].each do |path|
        get path
        refute_includes response.body, "Curated by"
      end
    end
  end

  test "pages showing a collection change with its order, and are unchanged until then" do
    with_collections do
      start = Time.utc(2026, 12, 19, 12)
      [ root_path, collections_path, collection_path("winter") ].each do |path|
        travel_to start
        get path
        etag = response.headers["ETag"]
        travel_to start + Collection::SHUFFLE_EVERY - 1.second
        get path, headers: { "If-None-Match" => etag }
        assert_response :not_modified, path
        travel_to start + Collection::SHUFFLE_EVERY
        get path, headers: { "If-None-Match" => etag }
        assert_response :success, path
      end

      get collection_path("winter")
      shown = css_select("[data-slot=card] a[href^='/themes/']").map { |a| a["href"].delete_prefix("/themes/") }.uniq
      assert_equal Catalog.current.find_collection("winter").shuffled.map(&:slug), shown
    end
  end

  test "home answers turbo frame requests with the frame and fresh filter chips" do
    get root_path(mode: "dark"), headers: { "Turbo-Frame" => "gallery" }
    assert_response :success
    assert_select "turbo-frame#gallery template[data-gallery-target=facetsUpdate]"
    assert_select "#gallery-facets a", count: 0
  end

  test "phones start with the first few themes of the gallery" do
    get root_path
    assert_select "#gallery [data-slot=card]:not([class~='max-sm:hidden'])", count: ThemeQuery::PHONE_STEP
    assert_select "[data-gallery-target=phoneSummary]:not([hidden])", /Showing #{ThemeQuery::PHONE_STEP} of/

    # An address for more pages shows all it names.
    get root_path(page: 2)
    assert_select "#gallery [class~='max-sm:hidden']", count: 0
    assert_select "[data-gallery-target=phoneSummary][hidden]"
  end

  test "home answers load more with just the next page" do
    get root_path(page: 2), headers: { "X-Gallery-Append" => "1" }
    assert_response :success
    assert_select "header, footer, turbo-frame", count: 0
    assert_select "[data-cards] [data-slot=card]", count: 24
    assert_select "[data-footer] a[href*='page=3']", text: "Load more"
  end

  test "surprise me redirects to a theme and is never cached" do
    get random_theme_path
    assert_response :see_other
    assert_match %r{/themes/[^/]+\z}, response.location
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "surprise me shows link-preview crawlers its own card instead of redirecting" do
    imessage = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_11_1) AppleWebKit/601.2.4 (KHTML, like Gecko) " \
               "Version/9.0.1 Safari/601.2.4 facebookexternalhit/1.1 Facebot Twitterbot/1.0"
    [ "Twitterbot/1.0", "Mozilla/5.0 (compatible; Discordbot/2.0; +https://discordapp.com)",
      "Slackbot-LinkExpanding 1.0 (+https://api.slack.com/robots)", "WhatsApp/2.23.20.0",
      "Mozilla/5.0 (compatible; Bluesky Cardyb/1.1)", imessage ].each do |user_agent|
      get random_theme_path, headers: { "User-Agent" => user_agent, "Accept" => "*/*" }
      assert_response :success, user_agent
      assert_equal "no-store", response.headers["Cache-Control"]
      assert_select "meta[property='og:title'][content^='Surprise me']"
      assert_select "meta[property='og:url'][content=?]", random_theme_url
      assert_select "meta[property='og:image'][content^='http'][content*='/random/og.jpg?v=']"
    end
  end

  test "surprise me still redirects people, in browsers and inside apps" do
    chrome = "Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36"
    [ chrome, "#{chrome} LinkedInApp", "#{chrome} [Pinterest/Android]" ].each do |user_agent|
      get random_theme_path, headers: { "User-Agent" => user_agent }
      assert_response :see_other, user_agent
    end
  end

  test "theme page shows install command, palette and og tags" do
    get theme_path("nujabes")
    assert_response :success
    assert_select "h1", "Nujabes"
    repo = Catalog.new(Catalog.snapshot).find("nujabes").repo
    assert_select "a[href=?][aria-label='View on GitHub'][title*=?]", repo, repo.delete_prefix("https://github.com/"), text: ""
    assert_select "figure img[alt='Nujabes theme preview'][width='1200']"
    assert_select "[data-theme-hero] header a[href=?]", artist_path("HalmyLyseas"), text: "HalmyLyseas"
    assert_select "dl dd a.font-mono[href*='/commit/']"
    assert_select "dl dd time"
    # TEMPORARY: the URL install until the slug-aware omarchy-theme-install ships (Theme#install_command).
    assert_select "code", "omarchy theme install https://github.com/HalmyLyseas/omarchy-nujabes-theme"
    assert_select "[data-copy-text-value=?]", "omarchy theme install https://github.com/HalmyLyseas/omarchy-nujabes-theme"
    assert_select "button[aria-label='Copy repository address'][data-copy-text-value=?]", "https://github.com/HalmyLyseas/omarchy-nujabes-theme"
    assert_select "[data-preview=terminal]"
    assert_select "[data-preview=editor]"
    assert_select "[data-preview=btop]"
    assert_select "[data-preview=files]"
    assert_select "[aria-hidden=true] > [data-preview=desktop]" # decoration, not content for screen readers
    assert_select "[data-preview=desktop]" do
      assert_select "a, button, input, [tabindex]", count: 0 # nothing focusable inside aria-hidden
    end
    assert_select "[data-preview=btop] span[style*='--p-magenta']"
    assert_select "[style*='--p-accent: #']"
    assert_select "body[style*='--primary: light-dark(']"
    assert_select "[data-controller=copy]", minimum: 2
    assert_select "meta[property='og:image'][content^='http'][content*='/themes/nujabes/og.jpg?v=']" # its share card
    assert_select "a[href=?]", artist_path("HalmyLyseas")
  end

  test "a supertheme is marked on its card and page, which say what it changes" do
    data = Catalog.snapshot.deep_dup
    entry = data["themes"].find { |t| t["slug"] == "nujabes" }
    entry.merge!("supertheme" => true, "mode" => "light", "modes" => %w[light dark], "pieces" => %w[bar sound unheard-of],
                 "omarchy_min" => "4.7.0", "installed_files" => %w[theme.toml])
    with_catalog(data) do
      get root_path(super: 1)
      assert_response :success
      assert_select "a[data-key=super][aria-current=true]", text: /Super/
      assert_select "#gallery-state[data-super='1']"
      assert_select "#gallery-state ~ div [data-slot=card]", count: 1
      assert_select "[data-slot=card] [role=img][title=Supertheme]", minimum: 1

      get theme_path("nujabes")
      assert_response :success
      assert_select "header h1 + a[href=?][title=Supertheme]", root_path(super: 1, anchor: "themes")
      assert_select "header [data-slot=badge]", text: "Omarchy v4.7+"
      assert_select "header a[href=?]", root_path(mode: "light", anchor: "themes"), text: "Light"
      assert_select "header a[href=?]", root_path(mode: "dark", anchor: "themes"), text: "Dark"
      assert_select "h2", text: "What this supertheme changes"
      assert_select "h2:contains('What this supertheme changes') ~ ul li", count: 2
      assert_select "h2 ~ ul li span", text: "Bar"
      assert_select "h2 ~ ul li span", text: "Plays at login"
      assert_select "li", text: "Needs Omarchy v4.7+"
      assert_select "code", text: "theme.toml"
    end
  end

  test "nothing about superthemes shows without one" do
    get root_path
    assert_select "a[data-key=super]", count: 0
    assert_select "[title=Supertheme]", count: 0
    get theme_path("nujabes")
    assert_select "h2", text: /What this (super)?theme changes/, count: 0
    assert_select "[data-slot=badge]", text: /Omarchy v/, count: 0
    assert_select "code", text: "colors.toml"
  end

  test "theme page shows similar themes and links to its accent" do
    get theme_path("nujabes")
    assert_select "h2", "Similar themes"
    assert_select "a[href*='color=%23b26ac6']", text: /Find themes with this accent/
    assert_select "[data-controller=carousel] ul[data-carousel-target=track] li [data-slot=card][data-theme-slug]", count: 9
    assert_select "[data-controller=carousel] button[data-carousel-target=next]"
  end

  test "theme page has the install box, the bottom install bar, and previous/next waiting for a list" do
    get theme_path("nujabes")
    assert_select "[data-controller=install-bar] [data-install-bar-target=box] code"
    assert_select "[data-install-bar-target=bar][inert] [data-controller=copy]"
    assert_select "[data-controller=theme-nav][data-theme-nav-slug-value=nujabes] nav[hidden] a[data-theme-nav-target=next][hidden]"
    assert_select "figure[data-controller=lightbox] dialog"
    assert_select "meta[name=view-transition][content=same-origin]"
    assert_select "figure > a img[style*='view-transition-name: theme-preview']"
  end

  test "gallery searches by color" do
    get root_path(color: "#b26ac6", filter: "all")
    assert_response :success
    assert_select "#gallery-state[data-color='#b26ac6']"
    assert_select "input[type=color][value='#b26ac6']"
    assert_select "a[aria-label='Clear color']"
    assert_select "#gallery-sort", count: 0
  end

  test "/themes redirects to the gallery" do
    get "/themes"
    assert_redirected_to root_path(anchor: "themes")
  end

  test "a mistyped theme or artist address suggests the closest ones" do
    get theme_path("nujabe")
    assert_response :not_found
    assert_select "h2", "Did you mean"
    assert_select "[data-slot=card] a[href=?]", theme_path("nujabes")

    get artist_path("halmylysea")
    assert_response :not_found
    assert_select "a[href=?]", artist_path("HalmyLyseas")

    # No word in it: an address that contains a listed theme's name ("nothing") is offered that theme.
    get theme_path("zzzzqqqq-xjkvw-qqzzxx")
    assert_response :not_found
    assert_select "h2", text: "Did you mean", count: 0
  end

  test "artists index sorts by stars and recent activity and can be filtered in place" do
    stats = Catalog.new(Catalog.snapshot).artist_stats
    get artists_path(sort: "stars")
    assert_response :success
    assert_select "ol li:first-of-type a[href=?]", artist_path(stats.max_by { |a| a[:stars] }[:login])
    assert_select "[data-controller=list-filter] input[type=search][data-list-filter-target=input]"
    assert_select "ol li[data-list-filter-target=item][data-text]", count: stats.size

    get artists_path(sort: "new")
    assert_response :success
    assert_select "select#artists-sort option[selected][value=new]"
    assert_select "select#artists-sort option[value=trending]", count: 0
    assert_select "select#artists-sort option[value=installs]", count: 0
  end

  test "artists index shows install counts and sorts by installs and trending when metrics are available" do
    artist = Catalog.new(Catalog.snapshot).artist_stats.min_by { |a| a[:stars] }
    target_slug = artist[:slugs].first
    original = Metrics.method(:current)
    Metrics.define_singleton_method(:current) do
      Metrics.new("generated_at" => "2026-12-22T18:00:00Z", "themes" => { target_slug => { "total" => 42, "week" => 10, "month" => 25 } })
    end

    get root_path
    assert_response :success
    assert_select "select[data-key=sort] option[selected][value=trending]"

    get artists_path
    assert_response :success
    assert_select "select#artists-sort option[selected][value=trending]"
    assert_select "ol li:first-of-type a[href=?]", artist_path(artist[:login])

    get artists_path(sort: "installs")
    assert_response :success
    assert_select "select#artists-sort option[value=trending]"
    assert_select "select#artists-sort option[selected][value=installs]"
    assert_select "ol li:first-of-type a[href=?]", artist_path(artist[:login])
    assert_select "ol li:first-of-type span[title='Installs across their themes']", text: /42/
    installs_etag = response.headers["ETag"]

    get artists_path(sort: "trending")
    assert_response :success
    assert_select "select#artists-sort option[selected][value=trending]"
    assert_select "ol li:first-of-type a[href=?]", artist_path(artist[:login])
    assert_not_equal installs_etag, response.headers["ETag"]

    get artist_path(artist[:login])
    assert_response :success
    assert_select "span[title='Installs across their themes']", text: /42/
  ensure
    Metrics.define_singleton_method(:current, original)
  end

  test "artist page has a header with totals and sorts its themes" do
    get artist_path("OldJobobo", sort: "name")
    assert_response :success
    assert_select "h1", /OldJobobo/
    assert_select "img[src*='github.com/OldJobobo.png']"
    assert_select "select#artist-sort option[selected][value=name]"
    assert_select "select#artist-sort option[value=trending]", count: 0
    assert_select "select#artist-sort option[value=installs]", count: 0
    names = css_select("[data-slot=card] a.truncate").map { |a| a.text.downcase }
    assert_equal names.sort, names
  end

  test "artist page sorts by installs and trending when metrics are available" do
    themes = Catalog.new(Catalog.snapshot).by_artist("OldJobobo")
    assert_operator themes.size, :>=, 2
    target = themes.min_by(&:stars)
    original = Metrics.method(:current)
    Metrics.define_singleton_method(:current) do
      Metrics.new("generated_at" => "2026-12-22T18:00:00Z", "themes" => { target.slug => { "total" => 999, "week" => 88, "month" => 200 } })
    end

    get artist_path("OldJobobo", sort: "installs")
    assert_response :success
    assert_select "select#artist-sort option[value=trending]"
    assert_select "select#artist-sort option[selected][value=installs]"
    assert_equal target.name, css_select("[data-slot=card] a.truncate").first.text
    installs_etag = response.headers["ETag"]

    get artist_path("OldJobobo", sort: "trending")
    assert_response :success
    assert_select "select#artist-sort option[selected][value=trending]"
    assert_equal target.name, css_select("[data-slot=card] a.truncate").first.text
    assert_not_equal installs_etag, response.headers["ETag"]
  ensure
    Metrics.define_singleton_method(:current, original)
  end

  test "guide offers the form beside its contents, with hooks for copy buttons and the live contents list" do
    get guide_path
    assert_select "[data-controller=toc] nav[aria-label='On this page'] a[data-toc-target=link]", count: 4
    assert_select "[data-controller=toc] a[href=?]", Rails.configuration.x.submit_url, text: /Open the submission form/
    assert_select "article[data-controller=code-copy] template[data-code-copy-target=button]"
  end

  test "unknown theme is a 404" do
    get theme_path("does-not-exist")
    assert_response :not_found
  end

  test "a dot in the slug is part of the slug, not a format" do
    assert_equal "/themes/nujabes.v2", theme_path("nujabes.v2")
    get "/themes/nujabes.v2"
    assert_response :not_found
    get "/themes/nujabes.json"
    assert_response :not_found
  end

  test "artists index lists every artist ranked by theme count" do
    get artists_path
    assert_response :success
    assert_select "h1", /\A\d+ Artists\z/
    assert_select "ol li", count: Catalog.new(Catalog.snapshot).artists.size
    assert_select "ol li:first-of-type a[href=?]", artist_path(top_artist)
    assert_select "ol li a[href=?]", artist_path("HalmyLyseas")

    get artists_path(sort: "name")
    assert_response :success
    first = Catalog.new(Catalog.snapshot).artists.min_by(&:downcase)
    assert_select "ol li:first-of-type a[href=?]", artist_path(first)
    assert_select "select#artists-sort option[selected][value=name]"
  end

  test "artist page lists themes" do
    get artist_path("HalmyLyseas")
    assert_response :success
    assert_select "h1", /HalmyLyseas/
    assert_select "[data-slot=card]", minimum: 1
    get artist_path("nobody-here-xyz")
    assert_response :not_found
  end

  test "guide renders as one page with the submission flow" do
    get guide_path
    assert_response :success
    assert_select "h1", count: 1
    assert_select "article h1", "Create & submit a theme"
    assert_select "article h2#make-a-theme"
    assert_select "article h2#submit-a-theme"
    assert_select "article h2#what-gets-checked"
    assert_select "article h2#install-update-and-remove"
    assert_select "article h3#the-preview-screenshot"
    assert_select "article a[href='#the-preview-screenshot']"
    assert_select "article img[src^='https://cdn.themes.omarchy.org/'][alt][width='1200'][height='675'][loading='lazy']", 1
    assert_select "article a[href=?]", Rails.configuration.x.submit_url
    assert_select "nav[aria-label='On this page'] a[href='#submit-a-theme']"
    get guide_page_path("nope")
    assert_response :not_found
    get guide_page_path("api") # hidden for now
    assert_response :not_found
    get guide_page_path("making-a-theme") # merged into the single page now
    assert_response :not_found
  end

  test "gallery cards offer the thumbnail in a srcset" do
    get root_path
    # Whichever theme comes first: the featured ones are shuffled every few minutes.
    theme = Catalog.new(Catalog.snapshot).find!(css_select("[data-slot=card]").first["data-theme-slug"])
    assert_select "[data-slot=card] img[srcset*=?][srcset*=?][sizes][loading=eager]",
      "#{theme.thumb} 480w", "#{theme.image} 1200w"
    assert_select "[data-slot=card] img[loading=lazy]"
  end

  test "public pages emit cache-control and ETag while random stays no-store" do
    get root_path
    assert_match "public", response.headers["Cache-Control"]
    assert_match "stale-while-revalidate", response.headers["Cache-Control"]
    assert response.headers["ETag"].present?

    get theme_path("nujabes")
    assert_match "public", response.headers["Cache-Control"]
    assert response.headers["ETag"].present?

    get sitemap_path
    assert_response :success
    assert_match "public", response.headers["Cache-Control"]

    get robots_path
    assert_response :success
    assert_match "public", response.headers["Cache-Control"]

    get random_theme_path
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "theme page shows installs only when metrics report them and shows archived notice" do
    original = Metrics.method(:current)
    Metrics.define_singleton_method(:current) do
      Metrics.new("generated_at" => "2026-12-22T18:00:00Z", "themes" => { "nujabes" => { "total" => 1234, "week" => 12, "month" => 50 } })
    end
    get theme_path("nujabes")
    assert_response :success
    assert_select "dt", text: "Installs"
    assert_select "dd", text: "1,234"

    Metrics.define_singleton_method(:current) { Metrics.empty }
    get theme_path("nujabes")
    assert_select "dt", text: "Installs", count: 0

    data = Catalog.snapshot
    data["themes"].find { |t| t["slug"] == "nujabes" }["archived"] = true
    assert_includes Theme.new(data["themes"].find { |t| t["slug"] == "nujabes" }).detailed_warnings.map { |w| w[:label] },
      "Upstream repository is archived"
  ensure
    Metrics.define_singleton_method(:current, original)
  end

  test "theme cards show install counts only when positive and omit mode icons" do
    original = Metrics.method(:current)
    Metrics.define_singleton_method(:current) do
      Metrics.new("generated_at" => "2026-12-22T18:00:00Z", "themes" => { "nujabes" => { "total" => 1234, "week" => 12, "month" => 50 } })
    end
    get root_path(q: "nujabes")
    assert_response :success
    assert_select "[data-slot=card][data-theme-slug=nujabes] span[title='Installs'][aria-label='1234 installs']", text: /1\.2k/
    assert_select "[data-slot=card] span[title='Dark theme']", count: 0
    assert_select "[data-slot=card] span[title='Light theme']", count: 0

    Metrics.define_singleton_method(:current) { Metrics.empty }
    get root_path(q: "nujabes")
    assert_response :success
    assert_select "[data-slot=card][data-theme-slug=nujabes] span[title='Installs']", count: 0
  ensure
    Metrics.define_singleton_method(:current, original)
  end

  test "theme page hero image loads first" do
    get theme_path("nujabes")
    assert_select "figure img[fetchpriority=high]"
    assert_select "figure > a img[loading]", count: 0
    assert_select "figure dialog img[loading=lazy]" # the full-size copy waits until it is opened
  end

  test "home canonical drops gallery params and the page has social tags" do
    get root_path(filter: "light", page: 2)
    assert_response :success
    assert_select "link[rel=canonical][href=?]", root_url
    assert_select "meta[property='og:url'][content=?]", root_url
    assert_select "meta[property='og:image'][content^='http'][content*='/assets/og-image-'][content$='.png']"
    assert_select "meta[property='og:image:width'][content='1200']"
    assert_select "meta[property='og:image:height'][content='630']"
    assert_select "meta[name='twitter:card'][content=summary_large_image]"
  end

  test "artists, artist and guide pages have canonical and og tags" do
    { artists_path(sort: "name") => artists_url, artist_path("HalmyLyseas") => artist_url("HalmyLyseas"),
      guide_path => guide_url }.each do |path, canonical|
      get path
      assert_response :success
      assert_select "link[rel=canonical][href=?]", canonical
      assert_select "meta[property='og:title']"
      assert_select "meta[property='og:image']"
    end
    assert_select "meta[name=description][content*=?]", "submit it to the marketplace"
  end

  test "the theme page gives the wallpaper count and their total size" do
    theme = Catalog.new(Catalog.snapshot).themes.max_by { |t| t.backgrounds["total_bytes"].to_i }
    get theme_path(theme)
    size = ActiveSupport::NumberHelper.number_to_human_size(theme.backgrounds["total_bytes"], precision: 2)
    assert_select "dt + dd", text: "#{theme.backgrounds["count"]} · #{size}"
  end

  test "pages set no cookies, so anyone can cache them" do
    theme = Catalog.new(Catalog.snapshot).themes.first
    [ root_path, artists_path, artist_path(theme.artist_login), theme_path(theme), guide_path ].each do |path|
      get path
      assert_response :success
      assert_nil response.headers["Set-Cookie"], path
      assert_select "meta[name='csrf-token']", count: 0
    end
  end

  test "titles name the page, then the marketplace, and match the social tags" do
    theme = Catalog.new(Catalog.snapshot).themes.first
    { root_path => "The Omarchy Theme Marketplace",
      theme_path(theme) => "#{theme.name} by #{theme.artist_login} - Omarchy Theme Marketplace",
      guide_path => "Create & submit a theme - Omarchy Theme Marketplace",
      artists_path => "Artists - Omarchy Theme Marketplace",
      artist_path("HalmyLyseas") => "Themes by HalmyLyseas - Omarchy Theme Marketplace" }.each do |path, title|
      get path
      assert_select "title", title
      assert_select "meta[property='og:title'][content=?]", title
      assert_select "meta[property='og:site_name'][content=?]", "Omarchy Theme Marketplace"
      assert_select "meta[name='twitter:site'][content=?]", "@omarchy"
      description = css_select("meta[name=description]").first["content"]
      assert_select "meta[property='og:description'][content=?]", description
    end
  end

  test "artist pages redirect to the catalog's spelling of the login" do
    get artist_path("halmylyseas")
    assert_response :moved_permanently
    assert_redirected_to artist_path("HalmyLyseas")
  end

  test "sitemap lists the pages, every theme and every artist" do
    get sitemap_path
    assert_response :success
    assert_equal "application/xml", response.media_type
    catalog = Catalog.new(Catalog.snapshot)
    xml = Nokogiri::XML(response.body)
    xml.remove_namespaces!
    locs = xml.xpath("//url/loc").map(&:text)
    assert_includes locs, root_url
    assert_includes locs, guide_url
    assert_includes locs, artists_url
    assert_includes locs, theme_url("nujabes")
    assert_includes locs, artist_url("HalmyLyseas")
    assert_includes locs, collections_url
    assert_equal 4 + catalog.collections.size + catalog.size + catalog.artists.size, locs.size
    nujabes = xml.xpath("//url[loc=$loc]/lastmod", nil, loc: theme_url("nujabes")).text
    assert_equal catalog.find("nujabes").pushed_at.utc.iso8601, nujabes
  end

  def with_catalog(data)
    original = Catalog.method(:snapshot)
    Catalog.define_singleton_method(:snapshot) { data }
    Catalog.reset!
    yield
  ensure
    Catalog.define_singleton_method(:snapshot, original)
    Catalog.reset!
  end

  # The snapshot with a winter collection of seven themes, for the length of the block.
  def with_collections(**extra)
    themes = Catalog.new(Catalog.snapshot).themes.first(7).map(&:slug)
    data = Catalog.snapshot.merge("collections" => [ { "slug" => "winter", "title" => "Winter collection",
      "from" => "12-01", "until" => "01-05", "themes" => themes, **extra.stringify_keys } ])
    original = Catalog.method(:snapshot)
    Catalog.define_singleton_method(:snapshot) { data }
    Catalog.reset!
    yield
  ensure
    Catalog.define_singleton_method(:snapshot, original)
    Catalog.reset!
  end

  test "robots.txt allows everything and points at the sitemap" do
    get "/robots.txt"
    assert_response :success
    assert_equal "text/plain", response.media_type
    assert_match(/^Allow: \/$/, response.body)
    everyone, previews = response.body.split("\n\n")
    assert_match(/^Disallow: \/random$/, everyone)
    assert_match(/^User-agent: Twitterbot$/, previews)
    assert_no_match(/Disallow/, previews)
    assert_match(/^Sitemap: #{Regexp.escape(sitemap_url)}$/, response.body)
  end

  private
    # Derived from the snapshot, not hardcoded: the catalog is refreshed regularly
    # and a bulk import can hand the lead to a different artist at any time.
    def top_artist = Catalog.new(Catalog.snapshot).artist_stats.first[:login]
end
