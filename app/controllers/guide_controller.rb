class GuideController < ApplicationController
  # One page: everything from making a theme to installing it lives in guide/pages/index.md,
  # as sections a reader can jump to. "api" stays unlisted (kept in guide/pages/api.md) until the
  # CDN moves to its production domain.
  PAGES = { "index" => "Guide" }.freeze

  # Page → markdown file, resolved once from the allowlist so no request value touches a path.
  FILES = PAGES.keys.index_with { |page| Rails.root.join("app/views/guide/pages", "#{page}.md") }.freeze

  # What the guide markdown is allowed to render. The source is a file in this repo rather than
  # user input, but sanitising here means the view never calls html_safe and a stray tag in a
  # future edit can't become script. "id" is not on Rails' default attribute list and the
  # heading anchors the page links to need it.
  # Images are for examples, such as a preview screenshot; the sanitizer still refuses a
  # javascript: or data: src.
  ALLOWED_TAGS = %w[a blockquote code em h2 h3 h4 img li ol p pre strong ul].freeze
  ALLOWED_ATTRIBUTES = %w[alt class height href id loading src width].freeze

  def show
    @page = PAGES.keys.find { |page| page == (params[:page].presence || "index") }
    raise NotFound, "No guide page #{params[:page]}" unless @page
    @title = PAGES.fetch(@page)
    return unless set_public_cache(max_age: 600, swr: 3600, extra_etag: [ "guide", @page ])

    @html = rendered_page(@page)
  end

  private

  def rendered_page(page)
    return render_markdown(FILES.fetch(page).read) if Rails.env.development?

    self.class.rendered_cache[page] ||= render_markdown(FILES.fetch(page).read).freeze
  end

  def self.rendered_cache
    @rendered_cache ||= {}
  end

  def render_markdown(source)
    html = Kramdown::Document.new(source, input: "GFM", syntax_highlighter: nil, hard_wrap: false).to_html
    helpers.sanitize(html, tags: ALLOWED_TAGS, attributes: ALLOWED_ATTRIBUTES)
  end
end
