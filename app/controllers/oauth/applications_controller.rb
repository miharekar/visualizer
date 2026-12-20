module Oauth
  class ApplicationsController < Doorkeeper::ApplicationsController
    before_action :require_authentication
    before_action :require_developer_access, only: %i[new create edit update] # rubocop:disable Rails/LexicallyScopedActionFilter

    def index
      @applications = Current.user.oauth_applications
    end

    def create
      @application = Doorkeeper::Application.new(application_params)
      @application.owner = Current.user
      if @application.save
        flash[:notice] = I18n.t("doorkeeper.flash.applications.create.notice")
        flash[:application_secret] = @application.plaintext_secret
        redirect_to oauth_application_url(@application)
      else
        render :new
      end
    end

    private

    def require_developer_access
      redirect_to premium_index_path, alert: "Creating and editing OAuth applications requires Premium." unless Current.user.developer_access?
    end

    def set_application
      @application = Current.user.oauth_applications.find(params[:id])
    end
  end
end
