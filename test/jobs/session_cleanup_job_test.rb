require "test_helper"

class SessionCleanupJobTest < ActiveJob::TestCase
  test "deletes sessions idle longer than TTL" do
    user = create(:user)
    stale = user.sessions.create!(updated_at: (Session::TTL + 1.day).ago)
    fresh = user.sessions.create!(updated_at: (Session::TTL - 1.day).ago)

    SessionCleanupJob.perform_now

    assert_not Session.exists?(stale.id)
    assert Session.exists?(fresh.id)
  end
end
