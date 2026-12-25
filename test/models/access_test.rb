require "test_helper"

class AccessTest < ActiveSupport::TestCase
  setup { travel_to Time.utc(2026, 6, 1, 12, 0, 5) }

  test "tier follows the user" do
    assert_equal :anonymous, Access.new(nil).tier
    assert_equal :free, Access.new(create(:user)).tier
    assert_equal :premium, Access.new(create(:user, :premium)).tier
  end

  test "rules per tier" do
    assert_equal [24.hours, nil, false, false, false, false, 5, 20, 50, 10], values(Access.new(nil))
    assert_equal [2.weeks, 1.month, true, true, true, true, 10, 50, 200, 100], values(Access.new(create(:user)))
    assert_equal [nil, nil, true, true, true, true, 100, 500, nil, 100], values(Access.new(create(:user, :premium)))
  end

  test "community shots are cut off by upload date at the window boundary" do
    inside = create(:shot, public: true, created_at: 24.hours.ago)
    outside = create(:shot, public: true, created_at: 24.hours.ago - 1.second)
    private_shot = create(:shot, public: false)

    assert_equal [inside], Access.new(nil).community_shots.to_a
    assert_includes Access.new(create(:user)).community_shots, outside
    assert_not_includes Access.new(create(:user, :premium)).community_shots, private_shot
  end

  test "free community window is 2 weeks even for own shots" do
    user = create(:user)
    inside = create(:shot, public: true, created_at: 2.weeks.ago)
    outside = create(:shot, public: true, created_at: 2.weeks.ago - 1.second)
    own_private = create(:shot, user:, created_at: 3.weeks.ago)
    own_old = create(:shot, user:, created_at: 1.month.ago - 1.minute)
    shots = Access.new(user).community_shots

    assert_includes shots, inside
    assert_not_includes shots, own_private
    assert_not_includes shots, outside
    assert_not_includes shots, own_old
  end

  test "personal and profile cutoffs put exact boundary shots in visible history only" do
    owner = create(:user)
    personal = create(:shot, user: owner, public: true, created_at: 1.month.ago)
    older = create(:shot, user: owner, public: true, created_at: 1.month.ago - 1.second)
    profile = create(:shot, user: owner, public: true, created_at: 2.weeks.ago)
    access = Access.new(owner)

    assert_equal [personal.id, profile.id].sort, access.personal_shots.pluck(:id).sort
    assert_equal [older], access.hidden_personal_shots.to_a
    assert_equal [profile], access.profile_shots(owner).to_a
    assert_equal [older.id, personal.id].sort, access.hidden_profile_shots(owner).pluck(:id).sort
  end

  test "profile history uses the community window even for the owner" do
    owner = create(:user)
    shot = create(:shot, user: owner, public: true, created_at: 3.weeks.ago)

    assert_includes Access.new(owner).personal_shots, shot
    assert_not_includes Access.new(owner).profile_shots(owner), shot
    assert_not_includes Access.new(create(:user)).profile_shots(owner), shot
    assert_includes Access.new(create(:user, :premium)).profile_shots(owner), shot
    assert_equal [shot], Access.new(create(:user)).hidden_profile_shots(owner).to_a
    assert_empty Access.new(create(:user, :premium)).hidden_profile_shots(owner)
  end

  test "quota allows up to the limit then reports the limit and seconds to retry" do
    access = Access.new(nil)
    5.times { assert_not access.quota("ip/1.1.1.1", reads: true).exceeded? }

    quota = access.quota("ip/1.1.1.1", reads: true)

    assert quota.exceeded?
    assert_equal "minute", quota.limit.label
    assert_equal 5, quota.limit.max
    assert_equal 0, quota.remaining
    assert quota.retry_after.between?(1, 60)
    assert_not access.quota("ip/2.2.2.2", reads: true).exceeded?
  end

  test "daily reads count only reads and premium has no daily cap" do
    access = Access.new(create(:user))
    Rails.cache.write("access/api/day/user/x/#{Access.bucket(1.day).first}", 200, expires_in: 1.day)

    assert_not access.quota("user/x", reads: false).exceeded?
    quota = access.quota("user/x", reads: true)
    assert quota.exceeded?
    assert_equal "day", quota.limit.label
    assert_not Access.new(create(:user, :premium)).quota("user/premium", reads: true).exceeded?
  end

  test "uploads are limited to 10 per rolling 24 hours for free users only" do
    user = create(:user)
    create_list(:shot, 9, user:)
    assert build(:shot, user:).valid?

    create(:shot, user:)
    assert_not build(:shot, user:).valid?
    assert_includes build(:shot, user:).tap(&:valid?).errors.full_messages.to_sentence, "daily limit of 10 shots"

    travel 25.hours do
      assert build(:shot, user:).valid?
    end
    assert build(:shot, user: create(:user, :premium)).valid?
  end

  test "counts reads multiple keys for a period in one lookup" do
    Access.hit("k1", period: 10.minutes)
    Access.hit("k1", period: 10.minutes)
    Access.hit("k2", period: 10.minutes)

    assert_equal({"k1" => 2, "k2" => 1, "k3" => 0}, Access.counts(%w[k1 k2 k3], period: 10.minutes))
  end

  private

  def values(access)
    [access.community_window, access.personal_window, access.community_search, access.compare, access.profile_downloads, access.raw_data, access.per_minute, access.per_ten_minutes, access.daily_reads, access.page_size]
  end
end
