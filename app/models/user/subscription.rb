class User::Subscription
  LAPSE_GRACE = 14.days
  COFFEE_MANAGEMENT_TRANSITIONS = {
    "off" => %w[on],
    "on" => %w[off suspended],
    "suspended" => %w[on off]
  }.freeze

  attr_reader :user

  def initialize(user)
    @user = user
  end

  def premium?
    user.premium_expires_at&.future? || user.supporter
  end

  def developer_access?
    user.developer? || premium?
  end

  def developer_integrations_active?
    developer_access? || (user.premium_expires_at.present? && user.premium_expires_at > LAPSE_GRACE.ago)
  end

  def can_manage_premium?
    user.creem_customer_id.present? || user.lemon_squeezy_customer_id.present?
  end

  def trial_eligible?
    user.premium_expires_at.nil?
  end

  def state
    if user.supporter
      :supporter
    elsif user.premium_expires_at.nil?
      :none
    elsif user.subscription_past_due? && user.premium_expires_at > LAPSE_GRACE.ago
      :past_due
    elsif premium?
      premium_state
    else
      :lapsed
    end
  end

  def sync(status:, expires_at:, **attributes)
    user.update!(subscription_status: status, premium_expires_at: expires_at, **attributes)
  end

  def lapse
    user.update!(coffee_management: "suspended") if user.coffee_management_on?
  end

  def resume
    user.update!(coffee_management: "on") if user.coffee_management_suspended?
  end

  private

  def premium_state
    case user.subscription_status
    when "trialing" then :trialing
    when "active" then :renewing
    when "canceling", "ended" then :ending
    when "paused" then :paused
    else :premium
    end
  end
end
