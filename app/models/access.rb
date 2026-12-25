class Access
  Rules = Data.define(:community_window, :personal_window, :community_search, :compare, :profile_downloads, :raw_data, :daily_uploads, :per_minute, :per_ten_minutes, :daily_reads, :page_size)
  Limit = Data.define(:period, :max, :label)
  Quota = Data.define(:limit, :count, :retry_after) do
    def exceeded?
      count > limit.max
    end

    def remaining
      [limit.max - count, 0].max
    end
  end

  TIERS = {
    anonymous: Rules.new(community_window: 24.hours, personal_window: nil, community_search: false, compare: false, profile_downloads: false, raw_data: false, daily_uploads: 0, per_minute: 5, per_ten_minutes: 20, daily_reads: 50, page_size: 10),
    free: Rules.new(community_window: 2.weeks, personal_window: 1.month, community_search: true, compare: true, profile_downloads: true, raw_data: true, daily_uploads: 10, per_minute: 10, per_ten_minutes: 50, daily_reads: 200, page_size: 100),
    premium: Rules.new(community_window: nil, personal_window: nil, community_search: true, compare: true, profile_downloads: true, raw_data: true, daily_uploads: nil, per_minute: 100, per_ten_minutes: 500, daily_reads: nil, page_size: 100)
  }.freeze

  attr_reader :user

  delegate :community_window, :personal_window, :community_search, :compare, :profile_downloads, :raw_data, :daily_uploads, :per_minute, :per_ten_minutes, :daily_reads, :page_size, to: :rules

  def self.hit(key, period:)
    window, retry_after = bucket(period)
    [Rails.cache.increment("access/#{key}/#{window}", 1, expires_in: retry_after.seconds).to_i, retry_after]
  end

  def self.count(key, period:)
    window, _ = bucket(period)
    Rails.cache.read("access/#{key}/#{window}").to_i
  end

  def self.counts(keys, period:)
    window, _ = bucket(period)
    cache_keys = keys.index_with { "access/#{it}/#{window}" }
    values = Rails.cache.read_multi(*cache_keys.values)
    cache_keys.transform_values { values[it].to_i }
  end

  def self.bucket(period, now: Time.current.to_i)
    window = now / period.to_i
    [window, (window + 1) * period.to_i - now]
  end

  def initialize(user)
    @user = user
  end

  def tier
    if user.nil?
      :anonymous
    elsif user.premium?
      :premium
    else
      :free
    end
  end

  def anonymous?
    tier == :anonymous
  end

  def premium?
    tier == :premium
  end

  def personal_shots
    within(user.shots, personal_window)
  end

  def hidden_personal_shots
    beyond(user.shots, personal_window)
  end

  def profile_shots(owner)
    within(profile_scope(owner), community_window)
  end

  def hidden_profile_shots(owner)
    beyond(profile_scope(owner), community_window)
  end

  def community_shots
    within(Shot.visible_or_owned_by_id(user&.id), community_window)
  end

  def hidden_community_shots(scope)
    beyond(scope, community_window)
  end

  def quota(identity, reads:)
    quotas = short_limits.map { hit(it, identity) }
    if reads && daily_reads
      quotas << (quotas.any?(&:exceeded?) ? peek(daily_limit, identity) : hit(daily_limit, identity))
    end
    quotas.select(&:exceeded?).max_by(&:retry_after) || quotas.last
  end

  private

  def rules
    TIERS.fetch(tier)
  end

  def profile_scope(owner)
    owner == user ? owner.shots : owner.shots.visible
  end

  def short_limits
    [Limit.new(1.minute, per_minute, "minute"), Limit.new(10.minutes, per_ten_minutes, "10 minutes")]
  end

  def daily_limit
    Limit.new(1.day, daily_reads, "day")
  end

  def hit(limit, identity)
    count, retry_after = self.class.hit("api/#{limit.label}/#{identity}", period: limit.period)
    Quota.new(limit:, count:, retry_after:)
  end

  def peek(limit, identity)
    count = self.class.count("api/#{limit.label}/#{identity}", period: limit.period) + 1
    Quota.new(limit:, count:, retry_after: self.class.bucket(limit.period).last)
  end

  def within(scope, window)
    window ? scope.where(created_at: window.ago..) : scope
  end

  def beyond(scope, window)
    window ? scope.where(created_at: ...window.ago) : scope.none
  end
end
