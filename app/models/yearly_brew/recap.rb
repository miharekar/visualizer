module YearlyBrew::Recap
  prepend MemoWise

  TOP_LIST_SIZE = 5
  TOP_ORIGINS_SIZE = 3
  BAG_KILOS = 0.25

  Summary = Data.define(:shots, :previous_shots, :brew_days, :kg_ground, :bags_equivalent, :litres, :hours, :joined_year, :first_year, :top_percent)
  Entry = Data.define(:name, :roaster, :shots)
  TopList = Data.define(:entries, :total)
  Origins = Data.define(:total, :top)
  BagLog = Data.define(:brewed, :finished, :frozen)

  memo_wise def year_summary
    if rows.any?
      joined_year = user.created_at.in_time_zone(zone).year
      kilos = rows.filter_map(&:dose).sum / 1000.0

      Summary.new(
        shots: rows.size,
        previous_shots: previous_year_shots,
        brew_days:,
        kg_ground: kilos.round(2),
        bags_equivalent: (kilos / BAG_KILOS).round,
        litres: (rows.filter_map(&:yield_weight).sum / 1000.0).round(2),
        hours: (rows.filter_map(&:duration).sum / 3600.0).round(2),
        joined_year:,
        first_year: joined_year >= year,
        top_percent: community.top_percent(rows.size)
      )
    end
  end

  def top_profiles
    top_list(profile_groups)
  end

  def top_roasters
    top_list(roaster_groups)
  end

  def top_coffees
    top_list(coffee_groups)
  end

  def origins
    Origins.new(total: origin_groups.size, top: entries(origin_groups.first(TOP_ORIGINS_SIZE))) if origin_groups.size >= 2
  end

  memo_wise def bag_log
    brewed = rows.filter_map { it.shot.coffee_bag_id }.uniq.size

    BagLog.new(brewed:, finished: user.coffee_bags.where(archived_at: year_range).count, frozen: user.coffee_bags.where(frozen_date: Date.new(year)..Date.new(year, 12, 31)).count) if brewed >= 2
  end

  private

  def previous_year_shots
    YearlyBrew.without_cleaning(user.shots.where(start_time: year_range(year - 1))).count
  end

  def top_list(groups)
    TopList.new(entries: entries(groups.first(TOP_LIST_SIZE)), total: groups.size) if groups.any?
  end

  def entries(groups)
    groups.map { Entry.new(name: it.name, roaster: it.roaster, shots: it.rows.size) }
  end
end
