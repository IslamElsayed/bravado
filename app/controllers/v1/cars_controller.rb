# frozen_string_literal: true

module V1
  class CarsController < ApplicationController
    SEARCH_PARAMS = %i[query price_min price_max page per_page].freeze

    def index
      user = User.find(params.require(:user_id))
      cars = Cars::SearchService.new(user, **search_params).call

      render json: CarBlueprint.render(cars)
    end

    private

    def search_params
      params.slice(*SEARCH_PARAMS).permit(*SEARCH_PARAMS).to_h.symbolize_keys
    end
  end
end
