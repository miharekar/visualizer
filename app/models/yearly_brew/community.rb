class YearlyBrew::Community
  BUCKETS = [1, 2, 5, 10, 25].freeze

  attr_reader :year, :shot_counts, :all_time_users, :all_time_shots

  def initialize(year)
    @year = year
    data = Rails.cache.fetch(["yearly_brew_community", "v2", year], expires_in: 12.hours, race_condition_ttl: 30.seconds) { load_data }
    @shot_counts = data[:shot_counts]
    @all_time_users = data[:all_time_users]
    @all_time_shots = data[:all_time_shots]
  end

  def total_shots
    shot_counts.sum
  end

  def brewers
    shot_counts.size
  end

  def top_percent(count)
    rank = shot_counts.count { it > count } + 1

    BUCKETS.find { rank * 100 <= it * brewers }
  end

  private

  def load_data
    {shot_counts: load_shot_counts, all_time_users: User.where(created_at: ...closes_at).count, all_time_shots: Shot.where(created_at: ...closes_at).count}
  end

  def load_shot_counts
    shots = Shot.where(start_time: Time.utc(year)...closes_at, created_at: ...closes_at).where.not(user_id: nil)

    YearlyBrew.without_cleaning(shots).group(:user_id).count.values.sort
  end

  def closes_at
    Time.utc(year + 1)
  end
end
