module ApplicationHelper
  SITE_NAME = "Omarchy Theme Marketplace".freeze
  DEFAULT_DESCRIPTION = "Browse, preview, and install color themes for Omarchy. A community marketplace " \
                        "built on top of the Omarchy Linux desktop.".freeze

  # A page's title and description, set once with content_for and used by <title>, the description
  # meta tag and the social tags alike. Pages name what they show, then " - Omarchy Theme Marketplace";
  # the home page is just "The Omarchy Theme Marketplace".
  def page_title
    content_for?(:title) ? content_for(:title) : "The #{SITE_NAME}"
  end

  def page_description
    content_for?(:description) ? content_for(:description) : DEFAULT_DESCRIPTION
  end

  def titled(name)
    "#{name} - #{SITE_NAME}"
  end

  # The README badges in public/, the same pictures for every theme: the header's logo, and the
  # Omarchy mark with the same lettering.
  BADGES = [ { file: "badge-logo.svg", width: 236, label: "logo badge" },
             { file: "badge.svg", width: 176, label: "mark badge" } ].freeze

  # A badge that links to a theme's page.
  def badge_markdown(theme, file)
    "[![Listed on #{SITE_NAME}](#{root_url}#{file})](#{theme_url(theme)})"
  end

  # A collection's curator, linked to their artist page, or to GitHub when they have no themes here.
  def curator_link(login, **options)
    if catalog.by_artist(login).any?
      link_to login, artist_path(login), **options
    else
      link_to login, "https://github.com/#{login}", target: "_blank", rel: "noopener", **options
    end
  end

  # "218 themes", or "12 themes for “neon”" while searching: shown in the gallery's filter bar
  # and announced to screen readers after each change.
  def gallery_summary(query)
    summary = "#{number_with_delimiter(query.total)} #{"theme".pluralize(query.total)}"
    summary += " for “#{query.query}”" if query.query.present?
    summary
  end
end
