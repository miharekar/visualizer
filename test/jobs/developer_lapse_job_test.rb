require "test_helper"

class DeveloperLapseJobTest < ActiveJob::TestCase
  test "sends only the latest due stage and never resends" do
    user = lapsed_user(0.days.ago - 1.hour)

    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      DeveloperLapseJob.perform_now
    end
    assert_equal ["developer_lapse_expired_#{user.premium_expires_at.to_i}"], user.reload.communication

    assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) { DeveloperLapseJob.perform_now }

    travel_to 7.days.from_now do
      assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
        DeveloperLapseJob.perform_now
      end
      assert_includes user.reload.communication.last, "developer_lapse_week_"
    end

    travel_to 14.days.from_now do
      assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
        DeveloperLapseJob.perform_now
      end
      assert_includes user.reload.communication.last, "developer_lapse_suspended_"
      assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) { DeveloperLapseJob.perform_now }
    end
  end

  test "past due users get no expired email and no marker, then the week email" do
    user = lapsed_user(1.hour.ago, subscription_status: "past_due")

    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      DeveloperLapseJob.perform_now
    end
    assert_empty user.reload.communication

    travel_to 7.days.from_now do
      assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
        DeveloperLapseJob.perform_now
      end
      assert_includes user.reload.communication.last, "developer_lapse_week_"
    end
  end

  test "stays on the week stage until 13 days have passed" do
    user = lapsed_user(12.days.ago - 23.hours)

    DeveloperLapseJob.perform_now

    assert_includes user.reload.communication.last, "developer_lapse_week_"
  end

  test "jumps straight to the last day stage" do
    user = lapsed_user(13.days.ago - 1.hour)

    DeveloperLapseJob.perform_now

    assert_includes user.reload.communication.last, "developer_lapse_last_day_"
  end

  test "a new lapse cycle gets new reminders" do
    user = lapsed_user(1.day.ago)
    DeveloperLapseJob.perform_now
    user.update!(premium_expires_at: 1.week.from_now)
    user.update!(premium_expires_at: 2.hours.ago)

    assert_enqueued_jobs 1, only: ActionMailer::MailDeliveryJob do
      DeveloperLapseJob.perform_now
    end
    assert_equal 2, user.reload.communication.size
  end

  test "skips users who are not eligible" do
    supporter = lapsed_user(2.days.ago, supporter: true)
    grandfathered = lapsed_user(2.days.ago, developer: true)
    active = lapsed_user(-2.days.ago)
    long_gone = lapsed_user(60.days.ago)
    no_integrations = create(:user, premium_expires_at: 2.days.ago)
    tokens_only = create(:user, premium_expires_at: 2.days.ago)
    Doorkeeper::AccessToken.create!(resource_owner_id: tokens_only.id, scopes: "read", expires_in: 365.days.to_i)

    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
      DeveloperLapseJob.perform_now
    end

    [supporter, grandfathered, active, long_gone, no_integrations, tokens_only].each { assert_empty it.reload.communication }
  end

  private

  def lapsed_user(expires_at, **attributes)
    create(:user, premium_expires_at: expires_at, **attributes).tap do
      Doorkeeper::Application.create!(name: "App", owner: it, redirect_uri: "https://example.com/cb")
    end
  end
end
