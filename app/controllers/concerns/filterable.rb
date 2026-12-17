module Filterable
  FILTERS = {
    profile_title: {autocomplete: true},
    bean_brand: {autocomplete: true},
    bean_type: {autocomplete: true},
    grinder_model: {autocomplete: true},
    bean_notes: {},
    espresso_notes: {}
  }.freeze

  SEARCH_PARAMS = [*FILTERS.keys, :user, :user_id, :tags, :canonical_coffee_bag_id, :start_date, :min_enjoyment, :max_enjoyment].freeze

  def searching?(except: [])
    (SEARCH_PARAMS - Array(except)).any? { params[it].present? }
  end

  def apply_standard_filters_to_shots
    FILTERS.each do |filter, options|
      next if params[filter].blank?

      column = params[filter].scan(/[[:alnum:]]/).size < 3 ? "LOWER(#{filter})" : filter
      @shots = @shots.where("#{column} ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(params[filter])}%")
    end
    apply_date_and_enjoyment_filters
  end

  def apply_date_and_enjoyment_filters
    if params[:start_date].present?
      start_date = Date.iso8601(params[:start_date]) rescue nil
      @shots = @shots.where(start_time: start_date.all_day) if start_date
    end
    @shots = @shots.where(espresso_enjoyment: (params[:min_enjoyment])..) if params[:min_enjoyment].to_i.positive?
    @shots = @shots.where(espresso_enjoyment: ..(params[:max_enjoyment])) if params[:max_enjoyment].present? && params[:max_enjoyment].to_i < 100
  end
end
