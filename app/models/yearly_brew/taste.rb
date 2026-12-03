module YearlyBrew::Taste
  MIN_RATED_SHOTS = 20
  MIN_RATED_PER_ENTRY = 3
  MIN_TASTED_SHOTS = 10

  BestRated = Data.define(:profile, :roaster, :coffee, :origin)
  Favorite = Data.define(:name, :roaster, :average, :rated_shots)
  Palate = Data.define(:shots, :averages)

  def best_rated
    BestRated.new(profile: favorite(profile_groups), roaster: favorite(roaster_groups), coffee: favorite(coffee_groups), origin: favorite(origin_groups)) if rated_rows.size >= MIN_RATED_SHOTS
  end

  def palate
    tasted = rows.map(&:shot).select { |shot| Shot::TASTING_ASSESSMENT_ATTRIBUTES.any? { shot[it].to_i.positive? } }

    Palate.new(shots: tasted.size, averages: Shot::TASTING_ASSESSMENT_ATTRIBUTES.index_with { attribute_average(tasted, it) }.compact) if tasted.size >= MIN_TASTED_SHOTS
  end

  private

  def favorite(groups)
    candidates = groups.map { |group| [group, group.rows.filter_map(&:enjoyment)] }.select { |_, values| values.size >= MIN_RATED_PER_ENTRY }
    group, ratings = candidates.max_by { |_, values| [average(values), values.size] }

    Favorite.new(name: group.name, roaster: group.roaster, average: average(ratings).round, rated_shots: ratings.size) if group
  end

  def attribute_average(shots, attribute)
    values = shots.map { it[attribute].to_i }.select(&:positive?)

    average(values).round(1) if values.any?
  end
end
