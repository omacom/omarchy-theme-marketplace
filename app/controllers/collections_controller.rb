# The curators' collections: the list of them, and each one's own page with every theme picked
# for it. Unlike a collection's turn on the home page, both answer all year, so a link shared in
# season keeps working.
class CollectionsController < ApplicationController
  def index
    # In season first, otherwise the curators' order.
    @collections = catalog.collections.partition(&:active?).flatten
  end

  def show
    @collection = catalog.find_collection(params[:slug]) || raise(NotFound, "No collection #{params[:slug].inspect}")
  end
end
