require "test_helper"

class PremiumFeedbackJobTest < ActiveJob::TestCase
  test "sends premium feedback only to cancelled users without prior cancelled premium communication" do
      eligible_user = create(:user, premium_expires_at: 4.days.ago)
      already_contacted_user = create(:user, premium_expires_at: 4.days.ago, communication: ["cancelled_premium"])
      not_eligible_yet_user = create(:user, premium_expires_at: 2.days.ago)
      premium_user = create(:user, premium_expires_at: 4.days.from_now)
      standard_user = create(:user, premium_expires_at: nil)
      supporter = create(:user, supporter: true)

      assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
        PremiumFeedbackJob.perform_now
      end

      assert_equal ["cancelled_premium"], eligible_user.reload.communication
      assert_equal ["cancelled_premium"], already_contacted_user.reload.communication
      assert_equal [], not_eligible_yet_user.reload.communication
      assert_equal [], premium_user.reload.communication
      assert_equal [], standard_user.reload.communication
      assert_equal [], supporter.reload.communication
    end

  test "skips supporters whose premium expiry is old" do
    supporter = create(:user, supporter: true, premium_expires_at: 4.days.ago)

    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      PremiumFeedbackJob.perform_now
    end

    assert_equal [], supporter.reload.communication
  end

  test "skips users whose payment is past due while within the grace period" do
    past_due = create(:user, premium_expires_at: 13.days.ago, subscription_status: "past_due")

    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      PremiumFeedbackJob.perform_now
    end

    assert_equal [], past_due.reload.communication
  end

  test "emails users stuck in past due once the grace period is over" do
    stuck = create(:user, premium_expires_at: 15.days.ago, subscription_status: "past_due")

    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      PremiumFeedbackJob.perform_now
    end

    assert_equal ["cancelled_premium"], stuck.reload.communication
  end

  test "still skips supporters stuck in past due" do
    supporter = create(:user, supporter: true, premium_expires_at: 30.days.ago, subscription_status: "past_due")

    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      PremiumFeedbackJob.perform_now
    end

    assert_equal [], supporter.reload.communication
  end

  test "includes users with an ended or unknown status" do
    ended = create(:user, premium_expires_at: 4.days.ago, subscription_status: "ended")
    unknown = create(:user, premium_expires_at: 4.days.ago, subscription_status: nil)

    assert_enqueued_jobs 2, only: ActionMailer::MailDeliveryJob do
      PremiumFeedbackJob.perform_now
    end

    assert_equal ["cancelled_premium"], ended.reload.communication
    assert_equal ["cancelled_premium"], unknown.reload.communication
  end
end
