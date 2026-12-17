class Shots::ProfilesController < ApplicationController
  before_action :require_profile_access
  rate_limit to: 30, within: 1.minute, name: "shot-profiles", by: -> { Current.user.id }, with: -> { redirect_back_or_to default_path, alert: "Too many downloads. Please try again later." }

  def show
    shot = Shot.find(params.expect(:shot_id))
    file = shot.profile_file(params[:format])

    if file
      send_data file[:data], filename: file[:filename], type: file[:type], disposition: "attachment"
    else
      redirect_back_or_to shot_path(shot), alert: "Shot does not have a profile."
    end
  rescue ActiveRecord::RecordNotFound
    redirect_to :root, alert: "Shot not found!"
  end

  private

  def require_profile_access
    request_authentication unless Current.access.profile_downloads
  end
end
