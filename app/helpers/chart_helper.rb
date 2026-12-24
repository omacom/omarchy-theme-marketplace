# Geometry for the line charts on /stats (stats/_growth). The plot is an SVG stretched over its
# box, in units of 0-100 both ways; the labels are HTML placed by percentage, so they keep their
# size at every width.
module ChartHelper
  # Chart titles on the stats page, in the type of the header's nav, and the quieter titles of the
  # ranked lists: its theme boards and the Top artists leaderboard.
  CHART_TITLE = "font-mono text-xs font-semibold tracking-[.05em] uppercase"
  LIST_TITLE = "font-mono text-sm font-medium"

  MAX_TICKS = 5
  MAX_MONTHS = 4
  # A date label closer than this to either end (percent of the width) would run into the first or
  # last day's label on a phone.
  MIN_LABEL_GAP = 22

  # Round numbers from 0 up to at least `max`.
  def chart_ticks(max)
    max = [ max, 1 ].max
    magnitude = 10**Math.log10(max).floor
    step = [ 0.2, 0.25, 0.5, 1, 2 ].map { |m| m * magnitude }
      .find { |s| s >= 1 && s == s.to_i && max.fdiv(s).ceil <= MAX_TICKS } || magnitude
    (0..(max / step.to_f).ceil).map { |i| (i * step).to_i }
  end

  def chart_x(index, count) = (index * 100.0 / [ count - 1, 1 ].max).round(3)
  def chart_y(value, top) = (100 - value * 100.0 / top).round(3)

  # An SVG path through every value, curved between them. The curve is monotone (Fritsch-Carlson):
  # it never rises above or dips below the values on either side, so it shows no total that wasn't.
  def chart_path(values, top)
    points = values.each_with_index.map { |v, i| [ chart_x(i, values.size), chart_y(v, top) ] }
    step = 100.0 / [ values.size - 1, 1 ].max
    rises = points.each_cons(2).map { |(_, a), (_, b)| b - a }
    # Half-steepness where the slope changes, flat where it turns; the ends follow their segment.
    slopes = [ rises.first, *rises.each_cons(2).map { |a, b| a * b <= 0 ? 0 : 2 * a * b / (a + b) }, rises.last ]

    curves = points.each_cons(2).with_index.map do |((x1, y1), (x2, y2)), i|
      "C#{(x1 + step / 3).round(3)},#{(y1 + slopes[i] / 3).round(3)} " \
        "#{(x2 - step / 3).round(3)},#{(y2 - slopes[i + 1] / 3).round(3)} #{x2},#{y2}"
    end
    "M#{points.first.join(",")} #{curves.join(" ")}"
  end

  # The dates to print under the plot, as [ date, percent from the left ]: the first and last day
  # and, between them, month starts (or a few evenly spaced days when there are none).
  def chart_dates(dates)
    last = dates.size - 1
    months = (1...last).select { |i| dates[i].day == 1 }
    between = if months.any?
      months.each_slice((months.size / MAX_MONTHS.to_f).ceil).map(&:first)
    else
      [ last / 3, last * 2 / 3 ].uniq
    end
    inner = between.select { |i| chart_x(i, dates.size).between?(MIN_LABEL_GAP, 100 - MIN_LABEL_GAP) }
    [ 0, *inner, last ].uniq.map { |i| [ dates[i], chart_x(i, dates.size) ] }
  end
end
