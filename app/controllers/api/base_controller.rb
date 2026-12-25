module Api
  class Api::BaseController < ActionController::Base # rubocop:disable Rails/ApplicationController
    include ActiveStorage::SetCurrent
    include Authentication
    include Authorization
    include Paginatable

    AUTH_FAILURE_LIMIT = 10
    AUTH_IP_FAILURE_LIMIT = 50
    AUTH_FAILURE_PERIOD = 10.minutes
    BASIC_AUTH_CACHE_TTL = 30.days

    class_attribute :public_api_reads, default: false, instance_accessor: false

    prepend_before_action :add_request_tags
    skip_before_action :verify_authenticity_token

    skip_before_action :reject_disabled_user, :reject_unconfirmed_user
    before_action :enforce_rate_limits, :reject_disabled_user, :reject_unconfirmed_user, :reject_suspended_developer, :ignore_token_without_read_scope
    rescue_from ActionController::ParameterMissing, with: :render_bad_parameters
    rescue_from ActiveSupport::MessageVerifier::InvalidSignature, with: :render_invalid_image

    private

    def add_request_tags
      Appsignal.add_tags(remote_ip: request.remote_ip, cloudflare_ip: request.headers["CF-Connecting-IP"], hetzner_lb: request.headers["X-Forwarded-For"])
    end

    def resume_session
      Current.session ||= session_from_doorkeeper || session_from_basic
    end

    def session_from_doorkeeper
      return unless valid_doorkeeper_token?

      user = User.find_by(id: doorkeeper_token.resource_owner_id)
      Session.new(user:) if user
    end

    def session_from_basic
      authenticate_with_http_basic do |email, password|
        user = basic_auth_user(email, password)
        next unless user

        Session.new(user:)
      end
    end

    def basic_auth_user(email, password)
      return unless email && email.force_encoding(Encoding::UTF_8).valid_encoding?

      user = User.find_by(email:)
      return user if user && Rails.cache.exist?(basic_auth_cache_key(user, password))

      failure_key = auth_failure_key(email)
      ip_key = "api-auth-failures/#{request.remote_ip}"
      counts = Access.counts([failure_key, ip_key], period: AUTH_FAILURE_PERIOD)
      if counts[failure_key] >= AUTH_FAILURE_LIMIT || counts[ip_key] >= AUTH_IP_FAILURE_LIMIT
        @auth_retry_after = Access.bucket(AUTH_FAILURE_PERIOD).last
        return
      end

      user = User.authenticate_by(email:, password:)
      if user
        Rails.cache.write(basic_auth_cache_key(user, password), true, expires_in: BASIC_AUTH_CACHE_TTL)
      else
        Access.hit(failure_key, period: AUTH_FAILURE_PERIOD)
        Access.hit(ip_key, period: AUTH_FAILURE_PERIOD)
      end
      user
    end

    def auth_failure_key(email)
      digest = OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, User.normalize_value_for(:email, email))
      "api-auth-failures/#{request.remote_ip}/#{digest}"
    end

    def basic_auth_cache_key(user, password)
      digest = OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "#{user.id}:#{user.password_digest}:#{password}")
      "api-basic-auth/#{digest}"
    end

    def verify_read_access
      doorkeeper_token ? doorkeeper_authorize! : verify_basic_user
    end

    def verify_upload_access
      doorkeeper_token ? doorkeeper_authorize!(:upload, :write) : verify_basic_user
    end

    def verify_write_access
      doorkeeper_token ? doorkeeper_authorize!(:write) : verify_basic_user
    end

    def render_disabled_user
      render json: {error: "This account has been disabled. Contact miha@visualizer.coffee for more information."}, status: :forbidden
    end

    def render_unconfirmed_user
      render json: {error: "Confirm your email address first. Sign in at visualizer.coffee to resend the confirmation email."}, status: :forbidden
    end

    def verify_basic_user
      head :unauthorized unless Current.user
    end

    def json_request?
      true
    end

    def render_bad_parameters(error)
      render json: {error: error.message}, status: :bad_request
    end

    def render_invalid_image
      render json: {error: "Image must be a file uploaded with multipart/form-data."}, status: :unprocessable_content
    end

    def enforce_rate_limits
      if @auth_retry_after
        render_rate_limit("Too many sign-in attempts", @auth_retry_after, upgrade: false)
      else
        user = Current.user unless ignore_read_token?
        access = Access.new(user)
        identity = user ? "user/#{user.id}" : "ip/#{request.remote_ip}"
        quota = access.quota(identity, reads: request.get? || request.head?)
        add_rate_limit_headers(quota)
        render_rate_limit("Rate limit of #{quota.limit.max} requests per #{quota.limit.label} reached", quota.retry_after, upgrade: !access.premium?) if quota.exceeded?
      end
    end

    def add_rate_limit_headers(quota)
      response.headers["X-RateLimit-Limit"] = quota.limit.max.to_s
      response.headers["X-RateLimit-Remaining"] = quota.remaining.to_s
      response.headers["X-RateLimit-Reset"] = (Time.current.to_i + quota.retry_after).to_s
    end

    def reject_suspended_developer
      if valid_doorkeeper_token? && doorkeeper_token.application_id
        owner = User.where(id: Doorkeeper::Application.where(id: doorkeeper_token.application_id).select(:owner_id)).first
        render json: {error: "This app's access to the Visualizer API is paused. Contact the app developer."}, status: :forbidden unless owner.developer_integrations_active?
      end
    end

    def ignore_read_token?
      self.class.public_api_reads && (request.get? || request.head?) && doorkeeper_token && !doorkeeper_token.includes_scope?("read")
    end

    def ignore_token_without_read_scope
      Current.session = nil if ignore_read_token?
    end

    def render_rate_limit(reason, retry_after, upgrade:)
      Rails.logger.warn("Rate limit exceeded cf_ip=#{request.headers['CF-Connecting-IP']}")
      response.headers["Retry-After"] = retry_after.to_s
      body = {error: "Too many requests. #{reason}. Try again in #{retry_after} #{"second".pluralize(retry_after)}.", retry_after:}
      body[:upgrade_url] = premium_index_url if upgrade
      render json: body, status: :too_many_requests
    end

    def render_access_denied(message)
      render json: {error: message, upgrade_url: premium_index_url}, status: :forbidden
    end
  end
end
