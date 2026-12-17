module Api
  class ShotsController < Api::BaseController
    include Shots::Editing
    include Filterable

    rate_limit to: 10, within: 1.minute, name: "api-full-1-minute", only: :index, if: -> { params[:full].present? }
    rate_limit to: 50, within: 10.minutes, name: "api-full-10-minutes", only: :index, if: -> { params[:full].present? }

    before_action :ignore_token_without_read_scope, except: %i[upload update destroy]
    before_action :verify_upload_access, only: %i[upload]
    before_action :verify_write_access, only: %i[destroy update]
    before_action :extract_file_content, only: %i[upload]
    before_action :load_users_shot, only: %i[update destroy]

    rescue_from "Seahorse::Client::NetworkingError" do |error|
      Rails.logger.warn("Shot storage unavailable: #{error.message}")
      render json: {error: "Shot storage temporarily unavailable. Please try again later."}, status: :service_unavailable
    end

    def index
      shots, paging = paginate(shots_for_index, with_counts: own_shots?)
      data = if params[:full].present?
        shots.with_notes.includes(:tags, :user, :coffee_bag, image_attachment: :blob).map { it.default_json(with_data: false) }
      else
        shots.select(:id, :start_time, :user_id, :updated_at).includes(:user).map { shot_summary(it) }
      end
      render json: {data:, paging:, user_id: Current.user&.id}
    rescue ArgumentError, RangeError
      render json: {error: "updated_after must be a Unix timestamp in seconds"}, status: :unprocessable_content
    rescue ActiveRecord::ActiveRecordError => e
      Appsignal.report_error(e)
      render json: {error: "Could not paginate"}, status: :unprocessable_content
    end

    def show
      with_shot do |shot|
        render json: shot.to_api_json(format: params[:format], with_data: !params[:essentials].presence)
      end
    end
    alias_method :download, :show

    def profile
      with_shot do |shot|
        if shot.parser.nil? || (params[:format] != "csv" && !shot.has_profile?)
          render json: {error: "Shot does not have a profile"}, status: :unprocessable_content
        elsif params[:format] == "csv"
          send_data shot.shot_data.csv_profile, filename: "#{shot.profile_title} from Visualizer.csv", type: "text/csv", disposition: "attachment"
        elsif params[:format] != "json" && shot.shot_data.tcl_profile_fields.present?
          send_data shot.shot_data.tcl_profile, filename: "#{shot.profile_title} from Visualizer.tcl", type: "application/x-tcl", disposition: "attachment"
        else
          send_data shot.shot_data.json_profile, filename: "#{shot.profile_title} from Visualizer.json", type: "application/json", disposition: "attachment"
        end
      end
    end

    def shared
      shared = SharedShot.find_by(code: params[:code].to_s.upcase)
      if shared
        render json: shared.shot.to_api_json(format: params[:format], with_data: params[:with_data].presence)
      elsif Current.user.present? && params[:code].blank?
        distinct_shots = Current.user.shared_shots.distinct.pluck(:shot_id)
        shots = Shot.where(id: distinct_shots).with_notes.includes(:tags, :user, :coffee_bag, image_attachment: :blob)
        render json: shots.map { it.to_api_json(format: params[:format], with_data: params[:with_data].presence) }
      else
        render json: {error: "Shared shot not found"}, status: :not_found
      end
    end

    def upload
      retried = false
      begin
        shot = Shot.from_file(Current.user, @file_content)
        saved = shot.save
      rescue ActiveRecord::RecordNotUnique
        raise if retried

        retried = true
        retry
      end
      if saved
        render json: {id: shot.id}
      else
        render json: {error: "Could not save the provided file. #{shot.errors.full_messages.join(", ")}"}, status: :unprocessable_content
      end
    rescue Parsers::Base::InvalidFile => e
      render json: {error: "Could not save the provided file. #{e.message}"}, status: :unprocessable_content
    end

    def update
      raise ActionController::UnknownFormat unless request.format.json?

      saved = false
      Shot.transaction(requires_new: true) do
        saved = @shot.update(update_shot_params)
        raise ActiveRecord::Rollback unless saved
      end
      if saved
        render json: @shot.to_api_json(format: params[:format], with_data: !params[:essentials].presence)
      else
        render json: {error: @shot.errors.full_messages.join(", ")}, status: :unprocessable_content
      end
    rescue ActionController::UnknownFormat
      render json: {error: "Request must be JSON."}, status: :unprocessable_content
    end

    def destroy
      @shot.destroy!
      render json: {success: true}
    end

    private

    def shot_summary(shot)
      if shot.shot_times_hidden?
        {id: shot.id}
      else
        {clock: shot.start_time.to_i, id: shot.id, updated_at: shot.updated_at.to_i}
      end
    end

    def shots_for_index
      @shots = own_shots? ? Current.user.shots : Shot.visible_or_owned_by_id(Current.user&.id)
      @shots = @shots.where("updated_at > ?", updated_after) if own_shots? && params[:updated_after].present?
      @shots = @shots.with_all_tag_slugs(params[:tags]) if params[:tags].present?
      @shots = @shots.where(user_id: params[:user_id]) if params[:user_id].present?
      @shots = @shots.where(canonical_coffee_bag_id: params[:canonical_coffee_bag_id]) if params[:canonical_coffee_bag_id].present?
      apply_standard_filters_to_shots
      @shots = @shots.non_premium unless Current.user&.premium?
      params[:sort] == "updated_at" ? @shots.order(updated_at: :desc) : @shots.by_start_time
    end

    def own_shots?
      Current.user.present? && params[:community].blank?
    end

    def updated_after
      raise ArgumentError unless params[:updated_after].match?(/\A\d+\z/)

      Time.zone.at(Integer(params[:updated_after]))
    end

    def ignore_token_without_read_scope
      Current.session = nil if doorkeeper_token && !doorkeeper_token.includes_scope?("read")
    end

    def load_users_shot
      @shot = Shot.with_notes.find_by(id: params[:id])
      return render json: {error: "Shot not found"}, status: :not_found unless @shot

      authorize! @shot
    end

    def with_shot
      id = params[:id].presence || params[:shot_id]
      shot = Shot.find_by(id:)
      if shot
        yield(shot)
      else
        render json: {error: "Shot not found"}, status: :not_found
      end
    end

    def extract_file_content
      @file_content = case request.content_type
      when /multipart\/form-data/
        params[:file]&.read
      when /application\/json/
        request.raw_post
      end
      return if @file_content.present?

      render json: {error: "No shot file provided. Provide a file parameter with a multipart/form-data request or a JSON body with a valid JSON object."}, status: :unprocessable_content
    end
  end
end
