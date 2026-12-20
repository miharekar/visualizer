class PremiumFeedbackJob < ApplicationJob
  prepend MemoWise

  EMAIL = "cancelled_premium"

  def perform(*args)
    expired_users_without_feedback.find_each do |user|
      user.with_lock do
        unless user.communication.include?(EMAIL)
          UserMailer.with(user:).cancelled_premium.deliver_later
          user.update!(communication: user.communication + [EMAIL])
        end
      end
    end
  end

  private

  def expired_users_without_feedback
    User
      .where(supporter: false, premium_expires_at: ..3.days.ago)
      .where("users.subscription_status IS DISTINCT FROM 'past_due' OR users.premium_expires_at <= ?", User::Subscription::LAPSE_GRACE.ago)
      .where.not("COALESCE(communication, '[]'::jsonb) @> :value::jsonb", value: "[\"#{EMAIL}\"]")
  end
end
