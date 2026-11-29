class CreemWebhookHandler
  EVENTS = %w[
    checkout_completed
    subscription_paid
    subscription_update
    subscription_canceled
    subscription_expired
    subscription_trialing
    subscription_scheduled_cancel
    subscription_unpaid
    subscription_active
    subscription_paused
    subscription_past_due
  ].freeze
  STATUSES = {
    "trialing" => "trialing",
    "active" => "active",
    "scheduled_cancel" => "canceling",
    "past_due" => "past_due",
    "unpaid" => "past_due",
    "paused" => "paused",
    "canceled" => "ended"
  }.freeze

  attr_reader :payload

  def initialize(request)
    payload = request.body.read
    raise Creem::SignatureVerificationError unless valid_signature?(payload, request.headers["creem-signature"])

    @payload = JSON.parse(payload)
  end

  def handle
    event = payload["eventType"].to_s.tr(".", "_")
    sync_subscription if EVENTS.include?(event)
  end

  private

  def sync_subscription
    subscription = Creem.new.get_subscription(subscription_id)
    user = find_user(subscription)
    raise Creem::UserNotFoundError unless user

    user.subscription.sync(status: status_for(user, subscription["status"]), expires_at: Time.zone.parse(subscription["current_period_end_date"]), creem_customer_id: subscription.dig("customer", "id"))
  end

  def subscription_id
    if payload["eventType"] == "checkout.completed"
      payload.dig("object", "subscription", "id")
    else
      payload.dig("object", "id")
    end
  end

  def find_user(subscription)
    User.find_by(creem_customer_id: subscription.dig("customer", "id")) || User.find_by(id: subscription.dig("metadata", "user_id")) || User.find_by(email: subscription.dig("customer", "email"))
  end

  def status_for(user, status)
    STATUSES.fetch(status) do
      Appsignal.set_message("Unknown Creem subscription status #{status.inspect} for user #{user.id}")
      user.subscription_status
    end
  end

  def valid_signature?(payload, signature)
    secret = Rails.application.credentials.creem.webhook_secret
    return false if secret.blank? || signature.blank?

    digest = OpenSSL::HMAC.hexdigest("SHA256", secret, payload)
    ActiveSupport::SecurityUtils.secure_compare(digest, signature)
  end
end
