class PremiumLapseJob < ApplicationJob
  queue_as :low

  def perform
    User.coffee_management_on.where(supporter: false, premium_expires_at: [nil, ..User::Subscription::LAPSE_GRACE.ago]).find_each { it.subscription.lapse }
  end
end
