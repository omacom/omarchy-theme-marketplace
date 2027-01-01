Rails.application.routes.draw do
  root "home#index"

  get "themes", to: redirect("/#themes")
  # Slugs may contain dots ("foo.v2"), which Rails would otherwise read as a format.
  get "themes/:slug", to: "themes#show", as: :theme, constraints: { slug: %r{[^/]+} }, format: false
  get "random", to: "themes#random", as: :random_theme
  get "collections", to: "collections#index", as: :collections
  get "collections/:slug", to: "collections#show", as: :collection, constraints: { slug: /[a-z0-9-]+/ }
  get "artists", to: "artists#index", as: :artists
  get "artists/:login", to: "artists#show", as: :artist, constraints: { login: /[A-Za-z0-9-]+/ }

  get "stats", to: "stats#show", as: :stats
  # The pictures its share buttons offer (StatsImage).
  get "stats/:image.png", to: "og_images#stats", as: :stats_image, constraints: { image: /[a-z-]+/ }, format: false

  # Share cards for og:image (OgImagesController).
  get "random/og.jpg", to: "og_images#random", as: :random_og_image, format: false
  get "themes/:slug/og.jpg", to: "og_images#theme", as: :theme_og_image, constraints: { slug: %r{[^/]+} }, format: false
  get "collections/:slug/og.jpg", to: "og_images#collection", as: :collection_og_image, constraints: { slug: /[a-z0-9-]+/ }, format: false
  get "artists/:login/og.jpg", to: "og_images#artist", as: :artist_og_image, constraints: { login: /[A-Za-z0-9-]+/ }, format: false

  get "guide", to: "guide#show", defaults: { page: "index" }, as: :guide
  get "guide/:page", to: "guide#show", as: :guide_page, constraints: { page: /[a-z0-9-]+/ }

  get "sitemap.xml", to: "seo#sitemap", as: :sitemap, format: false, defaults: { format: :xml }
  get "robots.txt", to: "seo#robots", as: :robots, format: false

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check
end
