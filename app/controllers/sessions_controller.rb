class SessionsController < ApplicationController
  before_action :require_authentication, except: %i[new create]
  skip_before_action :reject_disabled_user, :reject_unconfirmed_user, only: :destroy
  rate_limit to: 10, within: 3.minutes, name: "sessions-create", only: :create, with: -> { redirect_to new_session_url, alert: "Try again later." }

  def new; end

  def create
    user = User.authenticate_by(email: params[:email]&.downcase, password: params[:password])
    if user
      start_new_session_for user
      redirect_to after_authentication_url
    else
      redirect_to new_session_url, alert: "Try another email address or password."
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_url
  end

  def omniauth_failure
    Appsignal.set_message(params[:message])
    redirect_to root_url, alert: params.values_at(:strategy, :message).join(" ").titleize
  end

  private

  def handle_unverified_request
    if action_name == "create"
      redirect_to new_session_url, alert: "Your session expired. Please try again."
    else
      super
    end
  end
end
