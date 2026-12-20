require "test_helper"

class User::SubscriptionTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "coffee management transition graph covers every value" do
    assert_transition_graph(create(:user), :coffee_management, User::Subscription::COFFEE_MANAGEMENT_TRANSITIONS)
  end

  test "developer access and integrations" do
    assert_not build(:user).developer_access?
    assert_not build(:user).developer_integrations_active?
    assert build(:user, :premium).developer_access?
    assert build(:user, supporter: true).developer_access?
    assert build(:user, developer: true).developer_access?
    assert build(:user, developer: true, premium_expires_at: 1.year.ago).developer_integrations_active?

    lapsed = build(:user, premium_expires_at: 13.days.ago)
    assert_not lapsed.developer_access?
    assert lapsed.developer_integrations_active?
    assert_not build(:user, premium_expires_at: 15.days.ago).developer_integrations_active?
  end

  test "state for every combination" do
    future = 1.week.from_now
    past = 1.day.ago

    assert_equal :supporter, build(:user, supporter: true).subscription.state
    assert_equal :supporter, build(:user, supporter: true, premium_expires_at: past, subscription_status: "past_due").subscription.state
    assert_equal :none, build(:user).subscription.state
    assert_equal :past_due, build(:user, premium_expires_at: future, subscription_status: "past_due").subscription.state
    assert_equal :past_due, build(:user, premium_expires_at: past, subscription_status: "past_due").subscription.state
    assert_equal :past_due, build(:user, premium_expires_at: 13.days.ago, subscription_status: "past_due").subscription.state
    assert_equal :lapsed, build(:user, premium_expires_at: 15.days.ago, subscription_status: "past_due").subscription.state
    assert_equal :trialing, build(:user, premium_expires_at: future, subscription_status: "trialing").subscription.state
    assert_equal :renewing, build(:user, premium_expires_at: future, subscription_status: "active").subscription.state
    assert_equal :ending, build(:user, premium_expires_at: future, subscription_status: "canceling").subscription.state
    assert_equal :ending, build(:user, premium_expires_at: future, subscription_status: "ended").subscription.state
    assert_equal :paused, build(:user, premium_expires_at: future, subscription_status: "paused").subscription.state
    assert_equal :premium, build(:user, premium_expires_at: future).subscription.state
    assert_equal :lapsed, build(:user, premium_expires_at: past).subscription.state
    assert_equal :lapsed, build(:user, premium_expires_at: past, subscription_status: "ended").subscription.state
  end

  test "premium? follows supporter or a future expiry regardless of status" do
    assert build(:user, supporter: true).premium?
    assert build(:user, premium_expires_at: 1.day.from_now, subscription_status: "past_due").premium?
    assert_not build(:user, premium_expires_at: 1.day.ago, subscription_status: "active").premium?
    assert_not build(:user).premium?
  end

  test "can_manage_premium? needs a provider customer id" do
    assert_not build(:user).can_manage_premium?
    assert build(:user, creem_customer_id: "c").can_manage_premium?
    assert build(:user, lemon_squeezy_customer_id: "l").can_manage_premium?
  end

  test "trial_eligible? only before any premium expiry was recorded" do
    assert build(:user).subscription.trial_eligible?
    assert_not build(:user, premium_expires_at: 1.year.ago).subscription.trial_eligible?
  end

  test "sync writes status, expiry and extra attributes" do
    user = create(:user)
    expires_at = 1.month.from_now.change(usec: 0)

    user.subscription.sync(status: "active", expires_at:, creem_customer_id: "cust_1")

    assert_equal "active", user.reload.subscription_status
    assert_equal expires_at, user.premium_expires_at
    assert_equal "cust_1", user.creem_customer_id
  end

  test "sync rejects an unknown status" do
    user = create(:user)

    assert_raises(ActiveRecord::RecordInvalid) { user.subscription.sync(status: "bogus", expires_at: 1.day.from_now) }
  end

  test "lapse suspends coffee management and unlinks bags" do
    user = create(:user, coffee_management: "on", premium_expires_at: 15.days.ago)

    assert_enqueued_with(job: CoffeeManagementUpdateJob, args: [user]) do
      user.subscription.lapse
    end

    assert user.reload.coffee_management_suspended?
  end

  test "lapse leaves off users alone" do
    user = create(:user)

    user.subscription.lapse

    assert user.reload.coffee_management_off?
  end

  test "resume turns suspended coffee management back on" do
    user = create(:user, coffee_management: "on", premium_expires_at: 15.days.ago)
    user.subscription.lapse
    assert user.reload.coffee_management_suspended?

    user.subscription.resume

    assert user.reload.coffee_management_on?
  end

  test "resume leaves users who turned it off alone" do
    user = create(:user, :premium)

    user.subscription.resume

    assert user.reload.coffee_management_off?
  end

  test "premium coming back through sync resumes suspended coffee management" do
    user = create(:user, coffee_management: "on", premium_expires_at: 1.day.ago)
    user.subscription.lapse
    assert user.reload.coffee_management_suspended?

    assert_enqueued_with(job: CoffeeManagementUpdateJob) do
      user.subscription.sync(status: "active", expires_at: 1.month.from_now)
    end

    assert user.reload.coffee_management_on?
    assert user.coffee_management_enabled?
  end

  test "premium coming back while coffee management stayed on during grace relinks shots" do
    user = create(:user, coffee_management: "on", premium_expires_at: 5.days.ago)

    assert_enqueued_with(job: CoffeeManagementUpdateJob, args: [user]) do
      user.subscription.sync(status: "active", expires_at: 1.month.from_now)
    end
  end

  test "a supporter toggle on a lapsed user with coffee management on enqueues the relink" do
    user = create(:user, coffee_management: "on", premium_expires_at: 5.days.ago)

    assert_enqueued_with(job: CoffeeManagementUpdateJob, args: [user]) do
      user.update!(supporter: true)
    end
  end

  test "resuming a suspended user enqueues the relink exactly once" do
    user = create(:user, coffee_management: "on", premium_expires_at: 15.days.ago)
    user.subscription.lapse
    clear_enqueued_jobs

    assert_enqueued_jobs 1, only: CoffeeManagementUpdateJob do
      user.subscription.sync(status: "active", expires_at: 1.month.from_now)
    end

    assert user.reload.coffee_management_on?
  end

  test "renewing a user who never lapsed enqueues nothing" do
    user = create(:user, :with_coffee_management)
    clear_enqueued_jobs

    assert_no_enqueued_jobs only: CoffeeManagementUpdateJob do
      user.subscription.sync(status: "active", expires_at: 2.months.from_now)
    end
  end

  test "unrelated saves enqueue nothing" do
    user = create(:user, :with_coffee_management)
    lapsed = create(:user, coffee_management: "on", premium_expires_at: 5.days.ago)
    clear_enqueued_jobs

    assert_no_enqueued_jobs only: CoffeeManagementUpdateJob do
      user.update!(name: "Renamed")
      lapsed.update!(name: "Renamed")
    end
  end

  test "saving a paying user's shot enqueues nothing" do
    user = create(:user, coffee_management: "on", premium_expires_at: 1.month.from_now, supporter: false)
    shot = create(:shot, user:)
    clear_enqueued_jobs

    assert_no_enqueued_jobs only: CoffeeManagementUpdateJob do
      Shot.find(shot.id).update!(bean_weight: "18")
    end
  end

  test "turning coffee management on at the moment premium returns enqueues once" do
    user = create(:user, premium_expires_at: 5.days.ago)
    clear_enqueued_jobs

    assert_enqueued_jobs 1, only: CoffeeManagementUpdateJob do
      user.update!(coffee_management: "on", premium_expires_at: 1.month.from_now)
    end
  end

  test "becoming a supporter resumes suspended coffee management" do
    user = create(:user, coffee_management: "on")
    user.subscription.lapse

    user.update!(supporter: true)

    assert user.reload.coffee_management_on?
  end

  test "a lapsed user stays suspended while premium is gone" do
    user = create(:user, coffee_management: "on")
    user.subscription.lapse

    user.update!(name: "Renamed")

    assert user.reload.coffee_management_suspended?
    assert_not user.coffee_management_enabled?
  end

  test "coffee_management_enabled? needs premium and on" do
    assert create(:user, :with_coffee_management).coffee_management_enabled?
    assert_not create(:user, coffee_management: "on").coffee_management_enabled?
    assert_not create(:user, :premium).coffee_management_enabled?
  end

  test "a duplicated user gets its own subscription" do
    user = create(:user)
    copy = user.dup

    assert_not_same user.subscription, copy.subscription
    assert_same copy, copy.subscription.user
  end
end
