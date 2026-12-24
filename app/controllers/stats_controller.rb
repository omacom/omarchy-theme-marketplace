# /stats: the catalog and its installs in numbers, now and over time.
class StatsController < ApplicationController
  def show
    return unless set_public_cache(extra_etag: [ "stats", Date.current, metrics.generated_at ])

    @stats = Stats.new(catalog, metrics)
  end
end
