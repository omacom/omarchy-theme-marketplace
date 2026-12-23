# The curators' collections: the list of them, and each one's own page with every theme picked
# for it. Unlike a collection's turn on the home page, both answer all year, so a link shared in
# season keeps working.
class CollectionsController < ApplicationController
  def index
    return unless set_public_cache(extra_etag: [ "collections", Date.current ])

    @collections = catalog.collections
  end

  def show
    @collection = catalog.find_collection(params[:slug]) || raise(NotFound, "No collection #{params[:slug].inspect}")
    set_public_cache(extra_etag: [ "collection", Date.current, @collection.slug, metrics.generated_at ])
  end
end
