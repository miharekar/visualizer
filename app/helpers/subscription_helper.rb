module SubscriptionHelper
  def subscription_status_line(user)
    state = user.subscription.state
    date = user.premium_expires_at&.in_time_zone&.to_date&.to_fs(:long)

    case state
    when :supporter then "Premium supporter"
    when :trialing then "Free trial · ends #{date}"
    when :renewing then "Premium · renews #{date}"
    when :ending then "Premium · ends #{date}"
    when :paused then "Premium paused · ends #{date}"
    when :premium then "Premium · until #{date}"
    when :past_due then "Payment failed"
    when :lapsed then "Premium ended #{date}"
    end
  end
end
