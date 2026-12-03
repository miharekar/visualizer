module YearlyBrew::Brewing
  prepend MemoWise

  STYLES = %i[espresso long filter].freeze
  MIN_RECIPE_SHOTS = 10
  MIN_RATED_RECIPE_SHOTS = 10
  MIN_DATED_SHOTS = 10
  MAX_ROAST_AGE = 365

  Recipe = Data.define(:style, :shots, :dose, :yield_weight, :ratio, :duration, :duration_low, :duration_high)
  BestRecipe = Data.define(:style, :shots, :dose, :yield_weight, :duration, :enjoyment)
  RoastAge = Data.define(:median_days, :shots)
  Grinder = Data.define(:name, :shots)

  def house_recipe
    style, style_rows = favorite_style

    if style
      durations = style_rows.filter_map(&:duration)

      Recipe.new(
        style:,
        shots: style_rows.size,
        dose: median(style_rows.map(&:dose)).round(1),
        yield_weight: median(style_rows.map(&:yield_weight)).round(1),
        ratio: median(style_rows.map { it.yield_weight / it.dose }).round(2),
        duration: (median(durations).round(1) if durations.any?),
        duration_low: (percentile(durations, 25).round(1) if durations.any?),
        duration_high: (percentile(durations, 75).round(1) if durations.any?)
      )
    end
  end

  def best_rated_recipe
    style, style_rows = favorite_style
    best = best_rated_shots(style_rows.to_a.select(&:enjoyment)) if style

    if best
      durations = best.filter_map(&:duration)

      BestRecipe.new(
        style:,
        shots: best.size,
        dose: median(best.map(&:dose)).round(1),
        yield_weight: median(best.map(&:yield_weight)).round(1),
        duration: (median(durations).round(1) if durations.any?),
        enjoyment: average(best.map(&:enjoyment)).round(1)
      )
    end
  end

  def days_off_roast
    ages = roast_ages

    RoastAge.new(median_days: median(ages).round(1), shots: ages.size) if ages.size >= MIN_DATED_SHOTS
  end

  def top_grinder
    group = grinder_groups.first

    Grinder.new(name: group.name, shots: group.rows.size) if group
  end

  private

  def best_rated_shots(rated)
    if rated.size >= MIN_RATED_RECIPE_SHOTS
      cutoff = percentile(rated.map(&:enjoyment), 75)
      best = rated.select { it.enjoyment >= cutoff }

      best if best.size * 2 <= rated.size
    end
  end

  memo_wise def favorite_style
    by_style = rows.select { it.dose && it.yield_weight }.group_by { brew_style(it.yield_weight / it.dose) }
    style = STYLES.select { by_style.key?(it) }.max_by { by_style[it].size }

    [style, by_style[style]] if style && by_style[style].size >= MIN_RECIPE_SHOTS
  end

  def brew_style(ratio)
    if ratio < 1
      nil
    elsif ratio <= 4
      :espresso
    elsif ratio <= 10
      :long
    else
      :filter
    end
  end

  memo_wise def roast_ages
    rows.filter_map { roast_age(it) }.select { it.between?(0, MAX_ROAST_AGE) }
  end

  def roast_age(row)
    roast_date = row.coffee_bag&.roast_date || roast_date_from(row.shot.roast_date)

    (row.date - roast_date).to_i - row.coffee_bag&.freezer&.days(up_to: row.date).to_i if roast_date
  end
end
