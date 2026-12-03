module YearlyBrewHelper
  def bento_box_stats_2024(yearly_brew, personal: true)
    {
      most_brewed_coffee: {
        title: personal ? "Your Go-To Bean" : "Go-To Bean",
        stat: yearly_brew.most_brewed_coffee,
        description: "When #{personal ? "you" : "they"} find The One, #{personal ? "you" : "they"} stick with it. This coffee kept #{personal ? "you" : "them"} coming back for more."
      },
      most_used_profile: {
        title: "Favorite Recipe",
        stat: yearly_brew.most_used_profile,
        description: "If it ain't broke, don't fix it. #{possessive(personal).capitalize} trusted path to coffee happiness."
      },
      best_rated_coffee: {
        title: "Crown Jewel",
        stat: yearly_brew.best_rated_coffee
      },
      weekly_rhythm: {
        title: "Weekly Grind",
        stat: yearly_brew.shots_per_day_of_week.to_json,
        description: "Some days need more coffee than others. Here's #{possessive(personal)} week in shots."
      },
      monthly_enjoyment: {
        title: "Month by Month Enjoyment",
        stat: yearly_brew.monthly_enjoyments.to_json,
        description: "#{possessive(personal).capitalize} coffee satisfaction journey through the seasons."
      },
      busiest_month: {
        title: "Peak Coffee Season",
        stat: yearly_brew.month_with_most_shots,
        description: "When #{possessive(personal)} grinder worked overtime and #{possessive(personal)} tamper knew no rest."
      },
      most_active_day: {
        title: "Power Day",
        stat: yearly_brew.day_with_most_shots,
        description: "The day when #{possessive(personal)} coffee game is strongest. Coincidence? I think not!"
      },
      coffee_brewed: {
        title: "Liquid Gold",
        stat: "#{yearly_brew.amount_brewed} kg",
        description: "The total amount of coffee in #{possessive(personal)} cup. That's a lot of caffeine!"
      }
    }
  end

  def bento_box_position_classes_2024(index)
    is_middle_row = [3, 4].include?(index)

    col_span = is_middle_row ? "lg:col-span-3" : "lg:col-span-2"

    rounded_corners = []
    rounded_corners << "max-lg:rounded-t-[2rem] lg:rounded-tl-[2rem]" if index == 0 # rubocop:disable Style/NumericPredicate
    rounded_corners << "lg:rounded-tr-[2rem]" if index == 2
    rounded_corners << "lg:rounded-bl-[2rem]" if index == 5
    rounded_corners << "max-lg:rounded-b-[2rem] lg:rounded-br-[2rem]" if index == 7

    {col_span:, rounded_corners: rounded_corners.join(" ")}
  end

  def possessive(personal)
    personal ? "your" : "their"
  end

  def summary_metrics_2025(yearly_brew, personal: true)
    [
      {
        label: "Shots pulled",
        value: yearly_brew.shots_count,
        detail: delta_badge(yearly_brew.shots_count - yearly_brew.shots_count(:past))
      },
      {
        label: "Avg enjoyment",
        value: yearly_brew.average_enjoyment.positive? ? "#{yearly_brew.average_enjoyment}" : "—",
        detail: delta_badge(yearly_brew.average_enjoyment_change)
      },
      {
        label: "Brew time",
        value: human_time(yearly_brew.time_brewed(human: true)),
        detail: "In #{yearly_brew.brew_days_count} days"
      },
      {
        label: "Coffee used",
        value: "#{yearly_brew.amount_beans_used} kg",
        detail: "#{yearly_brew.amount_brewed} kg brewed"
      }
    ]
  end

  def highlight_cards_2025(yearly_brew, personal: true)
    {
      favorite_roaster: {
        title: personal ? "Roaster crush" : "Roaster of the year",
        stat: yearly_brew.favorite_roaster,
        body: "The roaster that kept the grinder busy."
      },
      most_brewed_coffee: {
        title: "Most brewed coffee",
        stat: yearly_brew.most_brewed_coffee,
        body: "The trusty beans that fueled the caffeine habit."
      },
      most_used_profile: {
        title: "Signature recipe",
        stat: yearly_brew.most_used_profile,
        body: "The profile dialed in for consistent magic."
      },
      best_rated_coffee: {
        title: "Crown jewel",
        stat: yearly_brew.best_rated_coffee,
        body: "Top-scoring cup of the year."
      }
    }
  end

  def habit_cards_2025(yearly_brew, personal: true)
    [
      {
        label: "Brew days",
        value: yearly_brew.brew_days_count,
        description: "Days that started (or ended) with coffee."
      },
      {
        label: "Longest streak",
        value: yearly_brew.longest_streak_days,
        description: "Consecutive days of brewing momentum."
      },
      {
        label: "Prime time",
        value: yearly_brew.favorite_hour || "—",
        description: "When the machine worked hardest."
      },
      {
        label: "Peak day",
        value: yearly_brew.day_with_most_shots || "—",
        description: "The day the coffee was needed most."
      }
    ]
  end

  def coffee_management_cards_2025(yearly_brew, personal: true)
    [
      {
        label: "Shots with coffee bag",
        value: yearly_brew.managed_shots_count,
        description: "#{yearly_brew.managed_shots_ratio}% of all shots were linked to a bag."
      },
      {
        label: "Coffee bags used",
        value: yearly_brew.managed_coffee_bags_count,
        description: "With #{yearly_brew.coffee_bags_added} bags purchased this year."
      },
      {
        label: "Archived",
        value: yearly_brew.coffee_bags_archived,
        description: "Coffee bags finished and tucked away."
      }
    ]
  end

  def delta_badge(change)
    return "No change vs last year" if change.nil? || change.zero?

    change.positive? ? "+#{change} vs last year" : "#{change} vs last year"
  end

  def human_time(hours_minutes_seconds)
    hours, minutes, seconds = hours_minutes_seconds
    parts = []
    parts << "#{hours}h" if hours.positive?
    parts << "#{minutes}m" if minutes.positive?
    parts << "#{seconds}s" if seconds.positive? && parts.size < 2
    parts = ["0s"] if parts.empty?
    parts.join(" ")
  end

  PERSONAS_2026 = {
    machine: {name: "The Machine", line: "Among the busiest grinders anywhere."},
    explorer: {name: "The Explorer", line: "Always another bag to open."},
    tinkerer: {name: "The Tinkerer", line: "Never met a profile it didn't want to tweak."},
    ritualist: {name: "The Ritualist", line: "Day in, day out."},
    night_owl: {name: "The Night Owl", line: "Espresso after dark."},
    weekend_barista: {name: "The Weekend Barista", line: "Weekends belong to the bar."},
    early_bird: {name: "The Early Bird", line: "Coffee before the world wakes up."},
    regular: {name: "The Regular", line: "Steady hands, steady shots."}
  }.freeze

  STYLES_2026 = {espresso: "espresso", long: "long-shot", filter: "filter"}.freeze

  def cards_2026(yearly_brew)
    persona = yearly_brew.persona

    [
      cover_card_2026(yearly_brew),
      rhythm_card_2026(yearly_brew),
      top_card_2026(yearly_brew),
      brewing_card_2026(yearly_brew),
      shelf_card_2026(yearly_brew),
      taste_card_2026(yearly_brew),
      persona_card_2026(yearly_brew, persona),
      summary_card_2026(yearly_brew, persona)
    ].compact
  end

  def letter_2026(yearly_brew)
    current = yearly_brew.community
    previous = yearly_brew.previous_community

    {
      shots: shots_in_millions_2026(current.total_shots),
      brewers: count_2026(current.brewers),
      growth: brewer_growth_2026(current.brewers, previous.brewers),
      users: compact_floor_2026(current.all_time_users),
      all_time_shots: compact_floor_2026(current.all_time_shots),
      final: Time.current >= Time.utc(yearly_brew.year + 1)
    }
  end

  private

  def compact_floor_2026(number)
    if number >= 1_000_000
      "#{number_with_precision((number / 10_000) / 100.0, precision: 2, strip_insignificant_zeros: true)} million"
    elsif number >= 1000
      "#{number_with_precision((number / 100) / 10.0, precision: 1, strip_insignificant_zeros: true)}k"
    else
      count_2026(number)
    end
  end

  def shots_in_millions_2026(shots)
    if shots >= 1_000_000
      "#{number_with_precision((shots / 10_000) / 100.0, precision: 2, strip_insignificant_zeros: true)} million"
    else
      count_2026(shots)
    end
  end

  def brewer_growth_2026(current, previous)
    growth = ((current - previous) * 100.0 / previous).round if previous.positive?

    growth if growth&.positive?
  end

  def card_2026(id, title, *blocks)
    blocks = blocks.compact

    {id:, title:, blocks:} if blocks.any?
  end

  def stats_block_2026(items)
    items = items.compact.first(4)

    {kind: "stats", items:} if items.any?
  end

  def stat_2026(label, value, note = nil)
    {label:, value: value.to_s, note:}.compact
  end

  def ranked_block_2026(heading, rows, unit: nil, numbered: true)
    {kind: "ranked", heading:, unit:, numbered:, rows:}.compact if rows.any?
  end

  def entry_rows_2026(entries)
    entries.map { {name: it.name, secondary: it.roaster, value: count_2026(it.shots)}.compact }
  end

  def shots_2026(number)
    "#{count_2026(number)} #{"shot".pluralize(number)}"
  end

  def labeled_2026(number, word)
    displayed = number.is_a?(Float) ? decimal_2026(number) : count_2026(number)

    word.pluralize(displayed == "1" ? 1 : 2)
  end

  def count_2026(number)
    number_with_delimiter(number)
  end

  def shown_2026?(number)
    decimal_2026(number) != "0"
  end

  def decimal_2026(number, precision = 1)
    number_with_precision(number, precision:, strip_insignificant_zeros: true, delimiter: ",")
  end

  def grams_2026(grams)
    "#{decimal_2026(grams)} g"
  end

  def seconds_2026(seconds)
    "#{decimal_2026(seconds)} s"
  end

  def percent_2026(share)
    "#{(share * 100).round}%"
  end

  def hour_2026(hour)
    format("%02d:00", hour)
  end

  def day_2026(date)
    date.strftime("%b %-d")
  end

  def cover_card_2026(yearly_brew)
    summary = yearly_brew.year_summary

    if summary
      card_2026("cover", nil, {
        kind: "cover",
        wordmark: ["Extracted", yearly_brew.year.to_s],
        stamp: stamp_2026(yearly_brew, summary),
        value: count_2026(summary.shots),
        label: "#{labeled_2026(summary.shots, "shot")} pulled",
        rank: rank_2026(yearly_brew.community.brewers, summary.top_percent),
        change: (shots_change_2026(summary, yearly_brew.year - 1) if summary.previous_shots.positive?),
        stats: cover_stats_2026(summary)
      }.compact)
    end
  end

  def stamp_2026(yearly_brew, summary)
    if summary.first_year
      "ROOKIE YEAR"
    else
      "YEAR #{yearly_brew.year - summary.joined_year + 1}"
    end
  end

  def rank_2026(brewers, top_percent)
    if brewers.positive? && top_percent
      "Top #{top_percent}% of #{count_2026(brewers)} brewers"
    elsif brewers.positive?
      "One of #{count_2026(brewers)} brewers"
    end
  end

  def shots_change_2026(summary, previous_year)
    change = summary.shots - summary.previous_shots

    if change.positive?
      "+#{count_2026(change)} vs #{previous_year}"
    elsif change.negative?
      "−#{count_2026(-change)} vs #{previous_year}"
    else
      "Same as #{previous_year}"
    end
  end

  def cover_stats_2026(summary)
    bags = ("~#{count_2026(summary.bags_equivalent)} #{labeled_2026(summary.bags_equivalent, "bag")}" if summary.bags_equivalent.positive?)

    [
      (stat_2026(labeled_2026(summary.brew_days, "brew day"), count_2026(summary.brew_days)) if summary.brew_days.positive?),
      (stat_2026("kg ground", decimal_2026(summary.kg_ground), bags) if shown_2026?(summary.kg_ground)),
      (stat_2026("#{labeled_2026(summary.litres, "litre")} in the cup", decimal_2026(summary.litres)) if shown_2026?(summary.litres)),
      (stat_2026("#{labeled_2026(summary.hours, "hour")} extracting", decimal_2026(summary.hours)) if shown_2026?(summary.hours))
    ].compact
  end

  def rhythm_card_2026(yearly_brew)
    rhythm = yearly_brew.rhythm

    if rhythm
      hours = {kind: "bars", heading: "Shots by hour", labels: Array.new(24) { format("%02d", it) }, values: rhythm.hours, highlight: rhythm.peak_hour, label_every: 6}
      streak = (stat_2026("longest streak", "#{count_2026(rhythm.streak_days)} days", "#{day_2026(rhythm.streak_from)} – #{day_2026(rhythm.streak_to)}") if rhythm.streak_days >= 3)
      stats = [stat_2026("peak hour", hour_2026(rhythm.peak_hour)), stat_2026("busiest weekday", rhythm.peak_weekday.to_s.capitalize), streak, stat_2026("biggest day", day_2026(rhythm.biggest_day), shots_2026(rhythm.biggest_day_shots))]

      card_2026("rhythm", "Daily rhythm", hours, stats_block_2026(stats))
    end
  end

  def top_card_2026(yearly_brew)
    lists = {"Profiles" => yearly_brew.top_profiles, "Coffees" => yearly_brew.top_coffees}.select { |_, list| list && list.total >= 2 }
    size = (lists.size == 1) ? 5 : 4

    card_2026("top", "On repeat", *lists.map { |name, list| ranked_block_2026("#{name} · #{count_2026(list.total)}", entry_rows_2026(list.entries.first(size)), unit: "shots") })
  end

  def brewing_card_2026(yearly_brew)
    recipe = yearly_brew.house_recipe
    extras = stats_block_2026([roast_stat_2026(yearly_brew.days_off_roast), grinder_stat_2026(yearly_brew.top_grinder)])

    card_2026("brewing", "Behind the bar", hero_block_2026(recipe), recipe_stats_block_2026(recipe), best_recipe_block_2026(yearly_brew.best_rated_recipe), extras)
  end

  def hero_block_2026(recipe)
    {kind: "hero", value: "#{grams_2026(recipe.dose)} → #{grams_2026(recipe.yield_weight)}", label: "#{STYLES_2026.fetch(recipe.style)} house recipe"} if recipe
  end

  def recipe_stats_block_2026(recipe)
    if recipe
      stats_block_2026([
        stat_2026("ratio", "1:#{decimal_2026(recipe.ratio)}"),
        (stat_2026("median time", seconds_2026(recipe.duration)) if recipe.duration),
        (stat_2026("most shots", "#{decimal_2026(recipe.duration_low, 0)}–#{seconds_2026(recipe.duration_high.round)}") if recipe.duration)
      ])
    end
  end

  def best_recipe_block_2026(recipe)
    if recipe
      name = "#{grams_2026(recipe.dose)} → #{grams_2026(recipe.yield_weight)}"
      name += " in #{seconds_2026(recipe.duration)}" if recipe.duration

      ranked_block_2026("Best-rated recipe", [{name:, secondary: "#{count_2026(recipe.shots)} top-rated #{"shot".pluralize(recipe.shots)}", value: recipe.enjoyment.round.to_s}], unit: "/100", numbered: false)
    end
  end

  def roast_stat_2026(roast_age)
    stat_2026("typical #{labeled_2026(roast_age.median_days, "day")} off roast", decimal_2026(roast_age.median_days)) if roast_age
  end

  def grinder_stat_2026(grinder)
    stat_2026("top grinder", grinder.name, shots_2026(grinder.shots)) if grinder
  end

  def shelf_card_2026(yearly_brew)
    roasters = yearly_brew.top_roasters
    roasters = nil unless roasters && roasters.total >= 2
    origins = yearly_brew.origins
    bag_log = yearly_brew.bag_log
    size = {0 => 5, 1 => 4}.fetch([origins, bag_log].compact.size, 3)

    card_2026("shelf", "Coffee shelf", roasters_block_2026(roasters, size), origins_block_2026(origins), bag_log_block_2026(bag_log))
  end

  def roasters_block_2026(roasters, size)
    ranked_block_2026("Roasters · #{count_2026(roasters.total)}", entry_rows_2026(roasters.entries.first(size)), unit: "shots") if roasters
  end

  def origins_block_2026(origins)
    ranked_block_2026("Origins · #{count_2026(origins.total)}", entry_rows_2026(origins.top), unit: "shots") if origins
  end

  def bag_log_block_2026(bag_log)
    if bag_log
      stats_block_2026([
        stat_2026("#{labeled_2026(bag_log.brewed, "bag")} brewed", count_2026(bag_log.brewed)),
        (stat_2026("#{labeled_2026(bag_log.finished, "bag")} finished", count_2026(bag_log.finished)) if bag_log.finished.positive?),
        (stat_2026("#{labeled_2026(bag_log.frozen, "bag")} frozen", count_2026(bag_log.frozen)) if bag_log.frozen.positive?)
      ])
    end
  end

  def taste_card_2026(yearly_brew)
    card_2026("taste", "What tasted best", favorites_block_2026(yearly_brew.best_rated), palate_block_2026(yearly_brew.palate))
  end

  def favorites_block_2026(best_rated)
    if best_rated
      favorites = {"Coffee" => best_rated.coffee, "Roaster" => best_rated.roaster, "Profile" => best_rated.profile, "Origin" => best_rated.origin}.select { |_, favorite| favorite }
      rows = favorites.map { |kind, favorite| {name: favorite.name, secondary: [kind, favorite.roaster].compact.join(" · "), value: favorite.average.to_s} }

      ranked_block_2026("Best rated", rows, unit: "/100", numbered: false)
    end
  end

  def palate_block_2026(palate)
    if palate
      averages = palate.averages
      highest = averages.values.index(averages.values.max)

      {kind: "bars", heading: "Palate · out of 15", labels: averages.keys.map { it.to_s.capitalize }, values: averages.values, max: 15, horizontal: true, highlight: highest}
    end
  end

  def persona_card_2026(yearly_brew, persona)
    if persona
      copy = PERSONAS_2026.fetch(persona.key)
      position = PERSONAS_2026.keys.index(persona.key) + 1
      main, rows = persona_numbers_2026(persona, yearly_brew.year_summary)

      card_2026("persona", nil, {kind: "persona", number: "No. #{format("%02d", position)} of #{format("%02d", PERSONAS_2026.size)}", index: position, name: copy[:name], line: copy[:line], main:, stats: rows.reject { it[:value] == "0" }})
    end
  end

  def persona_numbers_2026(persona, summary)
    stats = persona.stats
    total = stat_2026("shots pulled", count_2026(summary.shots))

    case persona.key
    when :machine then [{value: "Top #{stats[:top_percent]}%", label: "of all brewers"}, [total, stat_2026(labeled_2026(summary.brew_days, "brew day"), count_2026(summary.brew_days))]]
    when :explorer then [{value: count_2026(stats[:coffees]), label: labeled_2026(stats[:coffees], "coffee")}, [stat_2026(labeled_2026(stats[:roasters], "roaster"), count_2026(stats[:roasters])), total]]
    when :tinkerer then [{value: count_2026(stats[:profiles]), label: labeled_2026(stats[:profiles], "profile")}, [stat_2026("on the top profile", percent_2026(stats[:top_profile_share])), total]]
    when :ritualist then [{value: count_2026(stats[:streak_days]), label: "#{labeled_2026(stats[:streak_days], "day")} in a row"}, [stat_2026(labeled_2026(stats[:brew_days], "brew day"), count_2026(stats[:brew_days])), total]]
    when :night_owl then [{value: percent_2026(stats[:share]), label: "between 17:00 and 04:00"}, [stat_2026("peak hour", hour_2026(stats[:peak_hour])), total]]
    when :weekend_barista then [{value: percent_2026(stats[:share]), label: "on weekends"}, [stat_2026("busiest day", stats[:peak_weekday].to_s.capitalize), total]]
    when :early_bird then [{value: percent_2026(stats[:share]), label: "between 04:00 and 09:00"}, [stat_2026("peak hour", hour_2026(stats[:peak_hour])), total]]
    when :regular then [{value: decimal_2026(stats[:shots_per_brew_day]), label: "shots per brew day"}, [stat_2026(labeled_2026(stats[:brew_days], "brew day"), count_2026(stats[:brew_days])), total]]
    end
  end

  def summary_card_2026(yearly_brew, persona)
    summary = yearly_brew.year_summary

    if summary
      streak = yearly_brew.rhythm&.streak_days.to_i
      coffee = yearly_brew.top_coffees&.entries&.first
      profile = yearly_brew.top_profiles&.entries&.first
      grinder = yearly_brew.top_grinder
      items = [
        stat_2026(labeled_2026(summary.brew_days, "brew day"), count_2026(summary.brew_days)),
        (stat_2026("top profile", profile.name) if profile),
        (stat_2026("top coffee", coffee.name) if coffee),
        (stat_2026("kg ground", decimal_2026(summary.kg_ground)) if shown_2026?(summary.kg_ground)),
        (stat_2026("longest streak", "#{count_2026(streak)} days") if streak >= 3),
        (stat_2026("top grinder", grinder.name) if grinder)
      ].compact.first(6)

      card_2026("summary", nil, {kind: "receipt", header: "Extracted #{yearly_brew.year}", barista: (PERSONAS_2026.fetch(persona.key)[:name] if persona), items:, total: stat_2026("total", shots_2026(summary.shots)), footer: "See you in #{yearly_brew.year + 1}"}.compact)
    end
  end
end
