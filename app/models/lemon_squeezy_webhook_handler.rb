class LemonSqueezyWebhookHandler
  EVENTS = %w[subscription_created subscription_updated].freeze
  STATUSES = {
    "on_trial" => "trialing",
    "active" => "active",
    "cancelled" => "canceling",
    "past_due" => "past_due",
    "unpaid" => "past_due",
    "paused" => "paused",
    "expired" => "ended"
  }.freeze

  attr_reader :payload

  def initialize(request)
    payload = request.body.read
    raise LemonSqueezy::SignatureVerificationError unless valid_signature?(payload, request.headers["X-Signature"])

    @payload = JSON.parse(payload)
  end

  def handle
    method = payload.dig("meta", "event_name")
    __send__(method) if EVENTS.include?(method)
  end

  private

  def subscription_created
    update_premium_expiry(payload.dig("data", "id"))
  end

  def subscription_updated
    update_premium_expiry(payload.dig("data", "id"))
  end

  def update_premium_expiry(subscription_id)
    return unless subscription_id && user
    return if user.creem_customer_id.present?

    attributes = LemonSqueezy.new.get_subscription(subscription_id).dig("data", "attributes")
    user.subscription.sync(status: status_for(attributes["status"]), expires_at: attributes["ends_at"].presence || attributes["renews_at"], lemon_squeezy_customer_id:)
  end

  def status_for(status)
    STATUSES.fetch(status) do
      Appsignal.set_message("Unknown Lemon Squeezy subscription status #{status.inspect} for user #{user.id}")
      user.subscription_status
    end
  end

  def user
    @user ||= User.find_by(lemon_squeezy_customer_id:) || User.find_by(email:) || User.find_by(id: custom_data_user_id)
    return @user if @user

    Appsignal.set_message("No user found for #{email} / #{custom_data_user_id}")
  end

  def lemon_squeezy_customer_id
    payload.dig("data", "attributes", "customer_id")
  end

  def email
    payload.dig("data", "attributes", "user_email")
  end

  def custom_data_user_id
    payload.dig("meta", "custom_data", "user_id")
  end

  def valid_signature?(payload, signature)
    secret = Rails.application.credentials.lemon_squeezy&.webhook_secret
    return false if secret.blank? || signature.blank?

    digest = OpenSSL::HMAC.hexdigest("SHA256", secret, payload)
    ActiveSupport::SecurityUtils.secure_compare(digest, signature)
  end
end
