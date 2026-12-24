# frozen_string_literal: true

class CollectionsController < ApplicationController
  layout "public", only: :show

  def show
    @collection = Collection.listed.find_by uuid: params[:uuid]
    if @collection.blank?
      render_not_found_page
    else
      record_impression @collection

      @page_title = "#{@collection.name} - #{@collection.author.name}"
      @page_description = @collection.description
      @page_image = @collection.cover_url
    end
  end

  def share
    @collection = Collection.listed.find_by uuid: params[:collection_uuid]
    return render_not_found_page if @collection.blank?

    record_impression @collection, "share"
  end
end
