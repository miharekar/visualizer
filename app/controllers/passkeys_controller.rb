class PasskeysController < ApplicationController
  rate_limit to: 10, within: 3.minutes, name: "passkeys-callback", only: :callback, with: -> { head :too_many_requests }

  skip_forgery_protection only: %i[sign_in callback]
  before_action :require_authentication, except: %i[sign_in callback]

  def options
    options = WebAuthn::Credential.options_for_create(
      user: {id: Current.user.webauthn_id, name: Current.user.email, display_name: Current.user.display_name},
      exclude: Current.user.webauthn_credentials.pluck(:external_id),
      authenticator_selection: {resident_key: "required", user_verification: "required"}
    )
    session[:webauthn_challenge] = options.challenge
    render json: options
  end

  def create
    credential = WebAuthn::Credential.from_create(params.to_unsafe_h)
    credential.verify(session.delete(:webauthn_challenge), user_verification: true)
    Current.user.webauthn_credentials.create!(external_id: credential.id, public_key: credential.public_key, sign_count: credential.sign_count, nickname: params[:nickname].presence || "Passkey")

    render turbo_stream: replace_list, status: :created
  rescue WebAuthn::Error, ActiveRecord::RecordInvalid => e
    render json: {error: e.message}, status: :unprocessable_content
  end

  def destroy
    Current.user.webauthn_credentials.find(params[:id]).destroy!

    respond_to do
      it.turbo_stream { render turbo_stream: replace_list }
      it.html { redirect_to edit_profile_path }
    end
  end

  def sign_in
    opts = WebAuthn::Credential.options_for_get(user_verification: "required")
    session[:webauthn_challenge] = opts.challenge
    render json: opts
  end

  def callback
    credential = WebauthnCredential.find_by!(external_id: params[:id].to_s)
    assertion = WebAuthn::Credential.from_get(params.to_unsafe_h)
    assertion.verify(session.delete(:webauthn_challenge), public_key: credential.public_key, sign_count: credential.sign_count, user_verification: true)
    credential.update!(sign_count: assertion.sign_count, last_used_at: Time.current)
    start_new_session_for(credential.user)
    render json: {redirect_to: after_authentication_url}
  rescue ActiveRecord::RecordNotFound, WebAuthn::Error
    head :unauthorized
  end

  private

  def replace_list
    turbo_stream.replace("passkeys", partial: "passkeys/list")
  end
end
