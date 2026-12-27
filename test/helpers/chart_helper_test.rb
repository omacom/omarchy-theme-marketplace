require "test_helper"

class ChartHelperTest < ActionView::TestCase
  test "ticks are round whole numbers from zero that cover the maximum" do
    assert_equal [ 0, 200, 400, 600, 800, 1000 ], chart_ticks(982)
    [ 0, 1, 3, 7, 10, 99, 100, 101, 472, 584, 982, 1001, 45_678 ].each do |max|
      ticks = chart_ticks(max)
      assert_equal 0, ticks.first
      assert_operator ticks.last, :>=, max
      assert_operator ticks.size, :<=, ChartHelper::MAX_TICKS + 1
      assert_equal ticks.uniq, ticks
    end
  end

  test "ticks for a timeframe start just under its lowest value" do
    assert_equal [ 560, 565, 570, 575, 580, 585 ], chart_ticks(584, 561)
    assert_equal [ 41, 42, 43 ], chart_ticks(42, 42)
    [ [ 1, 0 ], [ 100, 99 ], [ 45_678, 45_001 ], [ 982, 3 ] ].each do |max, min|
      ticks = chart_ticks(max, min)
      assert_operator ticks.first, :<=, min
      assert_operator ticks.last, :>=, max
      assert_operator ticks.size, :<=, ChartHelper::MAX_TICKS + 2
    end
  end

  test "timeframes go back from the last day, at most to the first" do
    dates = (Date.new(2026, 9, 7)..Date.new(2026, 12, 24)).to_a
    growth = Stats::Growth.new(dates:, series: [ { values: dates.each_index.map { |i| 500 + i } }, { values: dates.each_index.to_a } ])
    frames = ChartHelper::TIMEFRAMES.keys.zip(chart_frames(growth)).to_h

    starts = frames.transform_values { |f| dates[f[:from]].iso8601 }
    assert_equal({ "1D" => "2026-12-23", "1W" => "2026-12-17", "1M" => "2026-11-24", "3M" => "2026-09-24",
      "6M" => "2026-09-07", "ALL" => "2026-09-07" }, starts)
    assert_equal frames["ALL"], frames["6M"]
    assert_equal %w[11 10 01], frames["1W"][:scales].keys
    assert_equal 0, frames["ALL"][:scales]["10"].first
    assert_equal 600, frames["1W"][:scales]["10"].first
    assert_equal [ "Dec 17", 0.0 ], frames["1W"][:dates].first

    two_days = Stats::Growth.new(dates: dates.first(2), series: [ { values: [ 3, 5 ] } ])
    assert chart_frames(two_days).all? { |f| f[:from].zero? }
  end

  test "the path passes through every value and never overshoots" do
    path = chart_path([ 0, 0, 80, 80, 100 ], 100)
    assert path.start_with?("M0.0,100.0 C")
    assert path.end_with?(" 100.0,0.0")
    ys = path.scan(/,(-?[\d.]+)/).flatten.map(&:to_f)
    assert_equal ys.sort.reverse, ys
    assert ys.all? { |y| y.between?(0, 100) }
  end

  test "date labels start and end with the range and keep their distance" do
    [ 2, 3, 10, 108, 500, 1500 ].each do |days|
      labels = chart_dates((Date.new(2026, 9, 7)...Date.new(2026, 9, 7) + days).to_a)
      assert_equal [ 0, 100 ], [ labels.first.last, labels.last.last ]
      assert_operator labels.size, :<=, ChartHelper::MAX_MONTHS + 2
      labels.each_cons(2) { |a, b| assert_operator b.last - a.last, :>=, 20 }
    end
  end
end
