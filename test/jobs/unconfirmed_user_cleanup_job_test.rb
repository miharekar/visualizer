require "test_helper"

class UnconfirmedUserCleanupJobTest < ActiveJob::TestCase
  test "destroys users unconfirmed for over 7 days" do
    stale = create(:user, :unconfirmed, created_at: 8.days.ago)
    fresh = create(:user, :unconfirmed, created_at: 6.days.ago)
    confirmed = create(:user, created_at: 8.days.ago)
    disabled = create(:user, :unconfirmed, :disabled, created_at: 8.days.ago)

    UnconfirmedUserCleanupJob.perform_now

    assert_not User.exists?(stale.id)
    assert User.exists?(fresh.id)
    assert User.exists?(confirmed.id)
    assert User.exists?(disabled.id)
  end

  test "keeps stale unconfirmed users with shots unconfirmed" do
    user = create(:user, :unconfirmed, :public, created_at: 8.days.ago)
    shot = create(:shot, user:, public: true)

    UnconfirmedUserCleanupJob.perform_now

    assert user.reload.unconfirmed?
    assert shot.reload.public?
  end

  test "still destroys stale unconfirmed users when an orphan shot exists" do
    former_owner = create(:user)
    orphan = create(:shot, user: former_owner)
    former_owner.destroy
    assert_nil orphan.reload.user_id
    stale = create(:user, :unconfirmed, created_at: 8.days.ago)
    with_shot = create(:user, :unconfirmed, created_at: 8.days.ago)
    create(:shot, user: with_shot)

    UnconfirmedUserCleanupJob.perform_now

    assert_not User.exists?(stale.id)
    assert User.exists?(with_shot.id)
    assert Shot.exists?(orphan.id)
  end
end
