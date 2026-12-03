module YearlyBrew::Persona
  MIN_PERSONA_SHOTS = 20
  MACHINE_TOP_PERCENT = 5
  EXPLORER_COFFEES = 20
  TINKERER_PROFILES = 15
  RITUALIST_STREAK_DAYS = 60
  NIGHT_OWL_SHARE = 0.5
  WEEKEND_BARISTA_SHARE = 0.45
  EARLY_BIRD_SHARE = 0.5

  Result = Data.define(:key, :stats)

  def persona
    machine_persona || explorer_persona || tinkerer_persona || ritualist_persona || time_persona || regular_persona if rows.size >= MIN_PERSONA_SHOTS
  end

  private

  def machine_persona
    top_percent = community.top_percent(rows.size)

    Result.new(key: :machine, stats: {shots: rows.size, top_percent:}) if top_percent && top_percent <= MACHINE_TOP_PERCENT
  end

  def explorer_persona
    Result.new(key: :explorer, stats: {coffees: coffee_groups.size, roasters: roaster_groups.size}) if coffee_groups.size >= EXPLORER_COFFEES
  end

  def tinkerer_persona
    Result.new(key: :tinkerer, stats: {profiles: profile_groups.size, top_profile_share: profile_groups.first.rows.size / rows.size.to_f}) if profile_groups.size >= TINKERER_PROFILES
  end

  def ritualist_persona
    Result.new(key: :ritualist, stats: {streak_days: rhythm.streak_days, brew_days:}) if rhythm.streak_days >= RITUALIST_STREAK_DAYS
  end

  def time_persona
    if rhythm.evening_share >= NIGHT_OWL_SHARE
      Result.new(key: :night_owl, stats: {share: rhythm.evening_share, peak_hour: rhythm.peak_hour})
    elsif rhythm.weekend_share >= WEEKEND_BARISTA_SHARE
      Result.new(key: :weekend_barista, stats: {share: rhythm.weekend_share, peak_weekday: rhythm.peak_weekday})
    elsif rhythm.early_share >= EARLY_BIRD_SHARE
      Result.new(key: :early_bird, stats: {share: rhythm.early_share, peak_hour: rhythm.peak_hour})
    end
  end

  def regular_persona
    Result.new(key: :regular, stats: {brew_days:, shots_per_brew_day: (rows.size / brew_days.to_f).round(1)})
  end
end
