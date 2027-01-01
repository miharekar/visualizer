class YearlyBrew::Community
  BUCKETS = [1, 2, 5, 10, 25].freeze

  attr_reader :year, :shot_counts

  def initialize(year)
    @year = year
    @shot_counts = Rails.cache.fetch(["yearly_brew_community", "v3", year], expires_in: 12.hours, race_condition_ttl: 30.seconds) { load_shot_counts }
  end

  def brewers
    shot_counts.size
  end

  def top_percent(count)
    rank = shot_counts.count { it > count } + 1

    BUCKETS.find { rank * 100 <= it * brewers }
  end

  private

  def load_shot_counts
    shots = Shot.where(start_time: Time.utc(year)...closes_at, created_at: ...closes_at).where.not(user_id: nil)

    YearlyBrew.without_cleaning(shots).group(:user_id).count.values.sort
  end

  def closes_at
    Time.utc(year + 1)
  end
end
