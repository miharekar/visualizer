module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :resume_session
    before_action :tag_request
    before_action :reject_disabled_user
    before_action :reject_unconfirmed_user
    helper_method :authenticated?
  end

  private

  def reject_disabled_user
    render_disabled_user if Current.user&.disabled?
  end

  def render_disabled_user
    render "sessions/disabled", formats: :html, status: :forbidden
  end

  def reject_unconfirmed_user
    render_unconfirmed_user if Current.user&.unconfirmed?
  end

  def render_unconfirmed_user
    render "sessions/unconfirmed", formats: :html, status: :forbidden
  end

  def default_path
    authenticated? ? shots_path : community_index_path
  end

  def authenticated?
    resume_session
  end

  def require_authentication
    resume_session || request_authentication
  end

  def resume_session
    Current.session ||= find_session_by_cookie
  end

  def find_session_by_cookie
    return if cookies.signed[:session_id].blank?

    Session.find_by(id: cookies.signed[:session_id])&.tap do |session|
      session.update!(updated_at: Time.current) if session.updated_at < 1.day.ago
    end
  end

  def request_authentication
    session[:return_to_after_authenticating] = request.get? || request.head? ? request.url : url_from(request.referer)
    redirect_to new_session_url
  end

  def after_authentication_url
    session.delete(:return_to_after_authenticating) || shots_url
  end

  def start_new_session_for(user)
    return_to = session[:return_to_after_authenticating]
    reset_session
    session[:return_to_after_authenticating] = return_to if return_to.present?
    user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do
      Current.session = it
      cookies.signed.permanent[:session_id] = {value: it.id, httponly: true, same_site: :lax}
    end
  end

  def terminate_session
    Current.session.destroy
    cookies.delete(:session_id)
  end

  def tag_request
    Appsignal.add_tags(user_id: Current.user&.id, remote_ip: request.remote_ip, cloudflare_ip: request.headers["CF-Connecting-IP"], hetzner_lb: request.headers["X-Forwarded-For"])
  end
end
