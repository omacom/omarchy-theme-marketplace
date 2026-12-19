# A collection's own page: every theme the curators picked for it. Unlike its turn on the home
# page, it answers all year, so a link shared in season keeps working.
class CollectionsController < ApplicationController
  def show
    @collection = catalog.find_collection(params[:slug]) || raise(NotFound, "No collection #{params[:slug].inspect}")
  end
end
