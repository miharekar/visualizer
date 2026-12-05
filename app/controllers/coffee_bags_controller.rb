class CoffeeBagsController < ApplicationController
  include Paginatable
  include CoffeeBags::Editing

  before_action :require_authentication
  before_action :check_premium!
  rate_limit to: 10, within: 1.minute, name: "coffee-bags-scrape-info", only: :scrape_info, by: -> { Current.user.id }, with: -> { render json: {error: "Too many requests. Please try again later."}, status: :too_many_requests }
  before_action :set_coffee_bag, only: %i[edit update duplicate destroy remove_image]
  before_action :load_coffee_bags, only: %i[index search]
  before_action :load_roasters, only: %i[new edit]

  def index; end

  def search
    @replace = true
    render :index
  end

  def new
    @coffee_bag = Current.user.coffee_bags.build(roaster_id: params[:roaster_id])
  end

  def edit; end

  def create
    @coffee_bag = Current.user.coffee_bags.build(coffee_bag_params)
    if @coffee_bag.save
      redirect_to coffee_bags_path(format: :html), notice: "#{@coffee_bag.display_name} was created."
    else
      load_roasters
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @coffee_bag.update(coffee_bag_params)
      redirect_to coffee_bags_path(format: :html), notice: "#{@coffee_bag.display_name} was updated."
    else
      load_roasters
      render :edit, status: :unprocessable_content
    end
  end

  def duplicate
    if params[:roast_date].blank?
      flash.now[:alert] = "Please provide a roast date to duplicate this coffee bag."
      load_roasters
      render :edit, status: :unprocessable_content
    else
      duplicate = @coffee_bag.duplicate(params[:roast_date])
      if duplicate.save
        redirect_to coffee_bags_path(format: :html), notice: "#{@coffee_bag.display_name} was duplicated as #{duplicate.display_name}."
      else
        flash.now[:alert] = "Failed to duplicate coffee bag."
        load_roasters
        render :edit, status: :unprocessable_content
      end
    end
  end

  def remove_image
    @coffee_bag.image.purge
    render turbo_stream: turbo_stream.remove("coffee-bag-image")
  end

  def scrape_info
    url = scrape_url
    if url
      Rails.logger.info "Scraping coffee bag info for #{url} by #{Current.user.id}"
      request_id = params[:request_id].presence || SecureRandom.uuid
      CoffeeBagScrapeJob.perform_later(Current.user, url.to_s, request_id)
      render json: {request_id:}, status: :accepted
    else
      render json: {error: "Please provide a valid HTTP or HTTPS URL."}, status: :unprocessable_content
    end
  end

  def destroy
    @coffee_bag.destroy!
    redirect_to coffee_bags_path(**params.permit(:roaster, :coffee), format: :html), notice: "#{@coffee_bag.display_name} was deleted."
  end

  private

  def scrape_url
    uri = URI.parse(params[:url].to_s.strip)
    uri if uri.is_a?(URI::HTTP) && uri.host.present? && CoffeeBagScraper::ALLOWED_PORTS.include?(uri.port)
  rescue URI::InvalidURIError
    nil
  end

  def set_coffee_bag
    @coffee_bag = Current.user.coffee_bags.find(params[:id])
  rescue ActiveRecord::RecordNotFound
    redirect_to coffee_bags_path, alert: "Coffee bag not found"
  end

  def load_coffee_bags
    @coffee_bags = Current.user.coffee_bags.by_brewability.by_roast_date.by_name.includes(:roaster).with_rich_text_notes.with_attached_image
    @coffee_bags = @coffee_bags.where(roaster_id: params[:roaster_id]) if params[:roaster_id].present?
    @coffee_bags = @coffee_bags.where("roasters.name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(params[:roaster])}%") if params[:roaster].present?
    @coffee_bags = @coffee_bags.where("coffee_bags.name ILIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(params[:coffee])}%") if params[:coffee].present?
    @coffee_bags, @offset = paginate_with_offset(@coffee_bags, items: 24, offset: params[:offset].to_i)
  end

  def load_roasters
    @roasters = Current.user.roasters.order_by_name.includes(:coffee_bags)
  end
end
