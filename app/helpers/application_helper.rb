module ApplicationHelper
  # "218 themes", or "12 themes for “neon”" while searching: shown in the gallery's filter bar
  # and announced to screen readers after each change.
  def gallery_summary(query)
    summary = "#{number_with_delimiter(query.total)} #{"theme".pluralize(query.total)}"
    summary += " for “#{query.query}”" if query.query.present?
    summary
  end
end
