class Shots::DetailsController < ApplicationController
  before_action :require_authentication
  rate_limit to: 60, within: 1.minute, name: "shot-details", by: -> { Current.user.id }, with: -> { render json: {error: "Too many requests. Please try again later."}, status: :too_many_requests }

  def show
    shot = Shot.find_by(id: params.expect(:shot_id))

    if shot
      render json: shot.to_api_json(format: nil, with_data: false)
    else
      render json: {error: "Shot not found"}, status: :not_found
    end
  end
end
