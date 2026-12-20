class DeveloperLapseJob < ApplicationJob
  queue_as :low

  STAGES = {"expired" => 0.days, "week" => 7.days, "last_day" => 13.days, "suspended" => User::Subscription::LAPSE_GRACE}.freeze
  SUSPENDED_NOTICE_WINDOW = 7.days

  def perform
    lapsed_developers.find_each do |user|
      stage = due_stage(user)
      key = "developer_lapse_#{stage}_#{user.premium_expires_at.to_i}"

      notify(user, stage, key) unless stage == "expired" && user.subscription_past_due?
    end
  end

  private

  def notify(user, stage, key)
    user.with_lock do
      unless user.communication.include?(key)
        UserMailer.with(user:, stage:).developer_lapse.deliver_later
        user.update!(communication: user.communication + [key])
      end
    end
  end

  def lapsed_developers
    lapsed = User.where(supporter: false, premium_expires_at: (User::Subscription::LAPSE_GRACE + SUSPENDED_NOTICE_WINDOW).ago..Time.current)
    lapsed.where(developer: false, id: Doorkeeper::Application.select(:owner_id))
  end

  def due_stage(user)
    elapsed = Time.current - user.premium_expires_at
    STAGES.select { |_, offset| elapsed >= offset }.keys.last
  end
end
