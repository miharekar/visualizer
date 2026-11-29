require "test_helper"

class PremiumLapseJobTest < ActiveJob::TestCase
  test "skips users still within the grace period" do
    user = create(:user, coffee_management: "on", premium_expires_at: 13.days.ago)

    assert_no_enqueued_jobs only: CoffeeManagementUpdateJob do
      PremiumLapseJob.perform_now
    end

    assert user.reload.coffee_management_on?
  end

  test "suspends users past the grace period and unlinks bags" do
    user = create(:user, coffee_management: "on", premium_expires_at: 15.days.ago)

    assert_enqueued_with(job: CoffeeManagementUpdateJob, args: [user]) do
      PremiumLapseJob.perform_now
    end

    assert user.reload.coffee_management_suspended?
  end

  test "skips supporters" do
    user = create(:user, coffee_management: "on", supporter: true, premium_expires_at: 30.days.ago)

    PremiumLapseJob.perform_now

    assert user.reload.coffee_management_on?
  end

  test "lapses users with no expiry date who aren't supporters" do
    user = create(:user, coffee_management: "on")

    PremiumLapseJob.perform_now

    assert user.reload.coffee_management_suspended?
  end

  test "leaves off and already suspended users alone" do
    off = create(:user, premium_expires_at: 30.days.ago)
    suspended = create(:user, coffee_management: "on")
    suspended.subscription.lapse

    assert_no_enqueued_jobs only: CoffeeManagementUpdateJob do
      PremiumLapseJob.perform_now
    end

    assert off.reload.coffee_management_off?
    assert suspended.reload.coffee_management_suspended?
  end

  test "selects with an explicit IS NULL OR <= condition" do
    sql = User.coffee_management_on.where(supporter: false, premium_expires_at: [nil, ..User::Subscription::LAPSE_GRACE.ago]).to_sql

    assert_match(/\("users"\."premium_expires_at" IS NULL OR \("users"\."premium_expires_at" <= '/, sql)
  end
end
