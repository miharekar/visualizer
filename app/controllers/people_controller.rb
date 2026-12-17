class PeopleController < ApplicationController
  include Paginatable

  def show
    @user = User.find_by(slug: params[:id])
    if @user.nil?
      @user = User.find_by(id: params[:id], public: true)
      if @user&.slug.present?
        redirect_to person_path(id: @user.slug), status: :moved_permanently
      else
        redirect_to community_index_path, alert: "User #{params[:id]} was not found"
      end
    elsif !@user.public
      redirect_to community_index_path, alert: "User #{params[:id]} was not found"
    else
      @premium_count = Current.access.hidden_profile_shots(@user).count
      @shots, @cursor = paginate_with_cursor(Current.access.profile_shots(@user).for_list, by: :start_time)
    end
  end

  def feed
    @user = User.find_by(slug: params[:id])
    if @user.nil?
      @user = User.find_by(id: params[:id], public: true)
      if @user&.slug.present?
        redirect_to feed_person_path(id: @user.slug), status: :moved_permanently
      else
        head :not_found
      end
    elsif !@user.public
      head :not_found
    else
      @shots = Current.access.profile_shots(@user).by_start_time.limit(30)
      render formats: :rss
    end
  end
end
