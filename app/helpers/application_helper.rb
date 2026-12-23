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

  # The README badge (public/badge.svg, the same picture for every theme) linking to a theme's page.
  def badge_markdown(theme)
    "[![#{SITE_NAME}](#{root_url}badge.svg)](#{theme_url(theme)})"
  end

  # "218 themes", or "12 themes for “neon”" while searching: shown in the gallery's filter bar
  # and announced to screen readers after each change.
  def gallery_summary(query)
    summary = "#{number_with_delimiter(query.total)} #{"theme".pluralize(query.total)}"
    summary += " for “#{query.query}”" if query.query.present?
    summary
  end
end
