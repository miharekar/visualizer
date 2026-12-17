class ShotsController < ApplicationController
  include Filterable
  include Paginatable
  include Shots::Editing

  MAX_UPLOAD_FILES = 30

  before_action :require_authentication, except: %i[show compare]
  before_action :require_compare_access, only: :compare
  before_action :load_shot, only: %i[show compare share beanconqueror]
  before_action :create_shared_shot, only: %i[share beanconqueror]
  before_action :load_users_shot, only: %i[edit update remove_image destroy]
  before_action :load_coffee_bags_for_form, only: :edit
  before_action :load_users_shots, only: %i[index search]
  before_action :load_related_shots, only: %i[show edit]
  before_action :load_compare_shots, only: :show

  rescue_from "Seahorse::Client::NetworkingError" do |error|
    Rails.logger.warn("Shot storage unavailable: #{error.message}")
    render plain: "Shot storage temporarily unavailable. Please try again later.", status: :service_unavailable
  end

  def index
    respond_to do |format|
      format.any(:html, :turbo_stream) { render(journal_view? ? "journals/index" : "shots/index") }
      format.json { render_api_endpoint_error }
    end
  end

  def search
    index
  end

  def show
    respond_to do |format|
      format.html { @chart = ShotChart.new(@shot, Current.user) if @shot.shot_data }
      format.json { render_api_endpoint_error }
    end
  rescue ShotChart::ParsedShot::NoData
    flash[:alert] = "This shot does not have enough chart data to compare."
    redirect_back_or_to default_path
  end

  def compare
    @comparison = Shot.find(params[:comparison])
    @chart = ShotChartCompare.new(@shot, @comparison, Current.user)
  rescue ActiveRecord::RecordNotFound
    flash[:alert] = "Comparison shot not found!"
    redirect_to(@shot || :root)
  end

  def share
    render json: {code: @shared_shot.code}
  end

  def beanconqueror
    redirect_to "https://beanconqueror.com?visualizerShare=#{@shared_shot.code}", allow_other_host: true
  end

  def new
    build_manual_shot
    load_coffee_bags_for_form
  end

  def edit
    authorize! @shot
  end

  def create
    if request.format.json?
      render_api_endpoint_error
    elsif params.key?(:shot)
      build_manual_shot
      if save_form_shot
        redirect_to @shot, notice: "Shot successfully created.", status: :see_other
      else
        load_coffee_bags_for_form
        render :new, status: :unprocessable_content
      end
    else
      upload_files
    end
  end

  def update
    authorize! @shot
    saved = @shot.with_lock do
      apply_brewdata_updates
      save_form_shot
    end
    if saved
      redirect_to @shot, notice: "Shot successfully updated.", status: :see_other
    else
      load_coffee_bags_for_form
      load_related_shots
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    return render_api_endpoint_error if request.format.json?

    authorize! @shot
    @shot.destroy!

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: [turbo_stream.remove(@shot), turbo_stream.remove(helpers.dom_id(@shot, :journal))]
      end
      format.html do
        flash[:notice] = "Shot successfully deleted."
        redirect_to action: :index
      end
    end
  end

  def remove_image
    authorize! @shot
    @shot.image.purge
    render turbo_stream: turbo_stream.remove("shot-image")
  end

  private

  def build_manual_shot
    @shot = Current.user.shots.build(start_time: Time.current, public: Current.user.public, sha: "manual:#{SecureRandom.uuid}")
  end

  def save_form_shot
    allowed = Shot.editable_attributes(Current.user)
    allowed += %i[start_time duration] if @shot.manual?
    attributes = params.expect(shot: allowed)
    saved = false
    Shot.transaction(requires_new: true) do
      @shot.assign_attributes(attributes)
      saved = @shot.save(context: [@shot.new_record? ? :create : :update, :manual_edit])
      raise ActiveRecord::Rollback unless saved
    end
    saved
  end

  def upload_files
    files = Array(params[:files])
    raise Parsers::Base::InvalidFile, "You can upload up to #{MAX_UPLOAD_FILES} files at once." if files.size > MAX_UPLOAD_FILES

    shots = files.map do |file|
      raise Parsers::Base::InvalidFile, "File is too large. The limit is #{ActiveSupport::NumberHelper.number_to_human_size(Parsers::Base::MAX_FILE_SIZE)}." if file.respond_to?(:size) && file.size > Parsers::Base::MAX_FILE_SIZE

      Shot.from_file(Current.user, file.read)
    end

    if shots.all?(&:save)
      flash[:notice] = "#{"Shot".pluralize(shots.count)} successfully uploaded."
    else
      flash[:alert] = if shots.any? { |shot| shot.errors[:base].present? && shot.errors.details[:base].any? { |e| e[:error] == :profile_file } }
        "You uploaded a profile file, not a history file. Please upload a history file."
      else
        {heading: "Could not save the provided #{"file".pluralize(files.count)}", text: shots.flat_map { |s| s.errors.full_messages.presence }.compact.uniq.join(" ")}
      end
    end
  rescue Parsers::Base::InvalidFile => e
    flash[:alert] = {heading: "Could not save the provided #{"file".pluralize(files.count)}", text: e.message}
  rescue StandardError => e
    Appsignal.report_error(e)
    flash[:alert] = "Something went wrong while uploading your file."
  ensure
    if params.key?(:drag)
      head(flash[:alert] ? :unprocessable_content : :ok)
    else
      redirect_to action: :index, format: :html
    end
  end

  def require_compare_access
    request_authentication unless Current.access.compare
  end

  def load_shot
    @shot = Shot.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    redirect_to :root, alert: "Shot not found!"
  end

  def load_users_shot
    @shot = Current.user.shots.with_notes.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    redirect_to shots_path, alert: "Shot not found!"
  end

  def load_users_shots
    return load_journal if journal_view?

    @shots = Current.access.personal_shots.with_attached_image
    @tag_slugs = params[:tags].to_s.split(",")
    @premium_count = Current.access.hidden_personal_shots.count
    @shots = @shots.search(params[:q], Current.user)
    apply_date_and_enjoyment_filters
    @coffee_bag = Current.user.coffee_bags.find_by(id: params[:coffee_bag]) if params[:coffee_bag].present?
    @shots = @shots.where(coffee_bag_id: @coffee_bag.id) if @coffee_bag
    @shots = @shots.with_all_tag_slugs(params[:tags]) if params[:tags].present?
    @shots_count = @shots.count

    @shots, @cursor = paginate_with_cursor(@shots.for_list, by: :start_time)
  end

  def load_journal
    @journal_search_id = params[:journal_search_id].presence || SecureRandom.uuid
    shots = journal.search(params)
    @shots_count = shots.count unless request.format.turbo_stream?
    @shots, @cursor = paginate_with_cursor(journal.for_list(shots), items: Journal::PAGE_SIZE, by: :start_time)
  end

  def load_related_shots
    @related_shots = @shot.related_shots.pluck(:id, :profile_title, :bean_type, :start_time).reject { it[3].nil? }.sort_by { it[3] }.reverse
  end

  def load_compare_shots
    return unless Current.user

    if @shot.user_id == Current.user.id
      @compare_shots = @related_shots
    else
      shots = Current.access.personal_shots.by_start_time.limit(15)
      @compare_shots = shots.pluck(:id, :profile_title, :bean_type, :start_time)
    end
  end

  def load_coffee_bags_for_form
    @coffee_bags = Current.user.coffee_bags.selectable_for([@shot]).to_a if Current.user.coffee_management_enabled?
  end

  def create_shared_shot
    @shared_shot = SharedShot.find_or_initialize_by(shot: @shot, user: Current.user)
    @shared_shot.created_at = Time.current
    @shared_shot.save!
  end
end
