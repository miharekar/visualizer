require "test_helper"

class YearlyBrew::CommunityTest < ActiveSupport::TestCase
  setup do
    @original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end

  teardown { Rails.cache = @original_cache }

  test "counts shots per user in the UTC year" do
    first, second = create_list(:user, 2)
    add_shots(first, 3)
    add_shots(second, 1)
    add_shots(first, 1, start_time: Time.utc(2025, 12, 31, 23, 59))
    add_shots(first, 1, start_time: Time.utc(2027, 1, 1))
    add_shots(first, 1, start_time: Time.utc(2026, 1, 1))

    community = YearlyBrew::Community.new(2026)

    assert_equal [1, 4], community.shot_counts
    assert_equal 5, community.total_shots
    assert_equal 2, community.brewers
  end

  test "ignores cleaning shots and shots without a user but keeps untitled ones" do
    user = create(:user)
    ["Descale", "Flush", "Warm up", nil, "", "Test shot", "Best Overall"].each { add_shots(user, 1, profile_title: it) }
    add_shots(nil, 5)

    community = YearlyBrew::Community.new(2026)

    assert_equal [4], community.shot_counts
  end

  test "is cached per year" do
    user = create(:user)
    add_shots(user, 2)
    add_shots(user, 3, start_time: Time.utc(2025, 6, 1), created_at: Time.utc(2025, 6, 1))

    assert_equal 2, YearlyBrew::Community.new(2026).total_shots

    add_shots(user, 1)

    assert_equal 2, YearlyBrew::Community.new(2026).total_shots
    assert_equal 3, YearlyBrew::Community.new(2025).total_shots
  end

  test "shots uploaded after the year ends no longer move the totals" do
    first, second = create_list(:user, 2)
    add_shots(first, 2)
    add_shots(second, 3, created_at: Time.utc(2027, 1, 2))

    community = YearlyBrew::Community.new(2026)

    assert_equal [2], community.shot_counts
    assert_equal [2], [community.total_shots]
    assert_equal 1, community.brewers
  end

  test "a shot uploaded exactly when the year ends is left out and one a second earlier is kept" do
    user = create(:user)
    add_shots(user, 1, created_at: Time.utc(2026, 12, 31, 23, 59, 59))
    add_shots(user, 1, created_at: Time.utc(2027, 1, 1))

    assert_equal [1], YearlyBrew::Community.new(2026).shot_counts
  end

  test "the previous year follows the same rule" do
    user = create(:user)
    add_shots(user, 2, start_time: Time.utc(2025, 6, 1), created_at: Time.utc(2025, 6, 1))
    add_shots(user, 3, start_time: Time.utc(2025, 6, 1), created_at: Time.utc(2026, 3, 1))

    assert_equal [2], YearlyBrew::Community.new(2025).shot_counts
  end

  test "all time totals count users and shots created before the year ends" do
    travel_to Time.utc(2026, 12, 1) do
      create_list(:user, 2)
    end
    late_user = nil
    travel_to Time.utc(2027, 1, 5) do
      late_user = create(:user)
    end
    user = User.order(:created_at).first
    add_shots(user, 2, start_time: Time.utc(2025, 3, 1), created_at: Time.utc(2025, 3, 1))
    add_shots(user, 3)
    add_shots(late_user, 4, created_at: Time.utc(2027, 1, 6))

    community = YearlyBrew::Community.new(2026)

    assert_equal 2, community.all_time_users
    assert_equal 5, community.all_time_shots
  end

  test "top_percent returns the smallest bucket the rank fits in" do
    community = community_with((1..100).to_a)

    assert_equal 1, community.top_percent(100)
    assert_equal 2, community.top_percent(99)
    assert_equal 5, community.top_percent(98)
    assert_equal 5, community.top_percent(96)
    assert_equal 10, community.top_percent(95)
    assert_equal 10, community.top_percent(91)
    assert_equal 25, community.top_percent(90)
    assert_equal 25, community.top_percent(76)
    assert_nil community.top_percent(75)
    assert_nil community.top_percent(0)
  end

  test "top_percent shares a rank between ties" do
    community = community_with([1] * 50 + [10] * 50)

    assert_equal 1, community.top_percent(10)
    assert_nil community.top_percent(1)
  end

  test "top_percent is nil without brewers" do
    assert_nil community_with([]).top_percent(5)
  end

  private

  def add_shots(user, count, **attributes)
    rows = Array.new(count) { {user_id: user&.id, sha: SecureRandom.uuid, start_time: Time.utc(2026, 6, 1), created_at: Time.utc(2026, 6, 1), profile_title: nil}.merge(attributes) }

    Shot.insert_all(rows) # rubocop:disable Rails/SkipsModelValidations
  end

  def community_with(counts)
    Rails.cache.write(["yearly_brew_community", "v2", 2026], {shot_counts: counts, all_time_users: 0, all_time_shots: 0})

    YearlyBrew::Community.new(2026)
  end
end
