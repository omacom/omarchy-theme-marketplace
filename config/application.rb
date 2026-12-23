require_relative "boot"

require "rails"
# The site is a read-only front end over the published catalog: no database, no background
# jobs, no mail, no websockets. Only Action Pack and Action View are loaded.
require "action_controller/railtie"
require "action_view/railtie"
require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module OmarchyMarketplaceSite
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Where omacom/omarchy-theme-registry publishes the catalog (R2). Same variable
    # name the registry uses. Set CDN_BASE_URL in .env locally and in
    # config/deploy.yml for the server; the default is the production domain.
    config.x.cdn_base_url = (ENV["CDN_BASE_URL"].presence || "https://cdn.themes.omarchy.org").delete_suffix("/")
    config.x.catalog_url = ENV["CATALOG_URL"].presence || "#{config.x.cdn_base_url}/v1/catalog.json"
    config.x.metrics_url = ENV["METRICS_URL"].presence

    # Where themes are submitted: the registry's "Submit a theme" issue form.
    config.x.registry_url = "https://github.com/omacom/omarchy-theme-registry"
    config.x.submit_url = "#{config.x.registry_url}/issues/new?template=submit-theme.yml"

    # The Omarchy plugin that browses and installs marketplace themes from the desktop
    # (tahayvr/omarchy-theme-marketplace-plugin). Its listing on the plugin marketplace is
    # the link the site promotes; the install command comes from its README.
    config.x.plugin_url = "https://plugins.omarchy.org/plugin.html?id=tahayvr.theme-marketplace"
    config.x.plugin_install_command = "omarchy plugin add https://github.com/tahayvr/omarchy-theme-marketplace-plugin --enable"

    # Every request is a GET with nothing to remember between them, so no session cookie
    # (and no CSRF token, which lives in the session). Pages stay cacheable by anyone.
    config.session_store :disabled

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
