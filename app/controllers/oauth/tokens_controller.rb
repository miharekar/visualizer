module Oauth
  class TokensController < Doorkeeper::TokensController
    before_action :reject_suspended_application, only: :create # rubocop:disable Rails/LexicallyScopedActionFilter

    private

    def reject_suspended_application
      owner = server.client&.application&.owner

      render json: {error: "unauthorized_client", error_description: "This app's access to the Visualizer API is paused. Contact the app developer."}, status: :bad_request if owner && !owner.developer_integrations_active?
    end
  end
end
