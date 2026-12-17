class CommunityController < ApplicationController
  include Filterable
  include Paginatable

  AUTOCOMPLETE_FILTERS = ([:user] + Filterable::FILTERS.keys).freeze

  rate_limit to: 30, within: 1.minute, name: "community-banner", only: :banner
  rate_limit to: 60, within: 1.minute, name: "community-autocomplete", only: :autocomplete

  before_action :require_search_access, only: %i[index banner autocomplete]

  def index
    load_shots
    @shots, @cursor = paginate_with_cursor(@shots.for_list, by: :start_time)

    respond_to do |format|
      format.html
      format.turbo_stream
      format.json { render_api_endpoint_error }
    end
  end

  def banner
    load_shots(Shot.visible)
    access = Current.access
    @premium_count = Rails.cache.fetch("premium_count/#{access.tier}/#{Digest::SHA256.hexdigest(@shots.to_sql)}", expires_in: 1.hour) { access.hidden_community_shots(@shots).count }
  end

  def autocomplete
    @filter = params[:filter].to_s.to_sym
    return head :not_found unless AUTOCOMPLETE_FILTERS.include?(@filter)

    @values = values_for_query(@filter, params[:q])

    respond_to do |format|
      format.html { render layout: false }
      format.json { render_api_endpoint_error }
    end
  end

  def trending
    @trending_24h = cached_trending("24h")
    @trending_30d = cached_trending("30d")
  end

  def unique_values_for(filter)
    if filter == :user
      User.visible_or_id(Current.user&.id).order_by_name
    else
      Rails.cache.read("unique_values_for_#{filter}")
    end
  end

  private

  def require_search_access
    if !Current.access.community_search && (action_name == "autocomplete" || searching?)
      action_name == "index" ? request_authentication : head(:unauthorized)
    end
  end

  def load_shots(scope = Current.access.community_shots)
    @shots = scope.includes(:user).with_attached_image
    apply_standard_filters_to_shots

    find_user_by_name if params[:user].present? && params[:user_id].blank?
    @shots = @shots.where(user_id: params[:user_id]) if params[:user_id].present?
  end

  def find_user_by_name
    user = values_for_query(:user, params[:user]).first
    return if user.nil?

    params[:user_id] = user.id
    params[:user] = user.display_name
  end

  def values_for_query(filter, query)
    return [] if query.blank? || query.length > 100

    query_parts = query.downcase.split
    values = unique_values_for(filter)
    return [] if values.blank?

    if filter == :user
      values.select { matches_query?(it.display_name, query_parts) }
    else
      values.select { matches_query?(it, query_parts) }
    end
  end

  def matches_query?(text, query_parts)
    haystack = text.to_s.downcase
    index = 0
    query_parts.all? do |part|
      found = haystack.index(part, index)
      index = found + part.length if found
      found
    end
  end

  def cached_trending(window)
    Rails.cache.read("community/trending/#{window}") || {profiles: [], parsers: [], public_count: 0, total_count: 0}
  end
end
