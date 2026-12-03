require "test_helper"

class YearlyBrewTest < ActiveSupport::TestCase
  ZONE = ActiveSupport::TimeZone["Australia/Melbourne"]
  SHOT_DEFAULTS = %i[profile_title bean_brand bean_type grinder_model bean_weight drink_weight duration espresso_enjoyment roast_date coffee_bag_id canonical_coffee_bag_id fragrance flavor acidity sweetness].index_with(nil)

  setup do
    @original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    @user = create(:user, :premium, timezone: "Australia/Melbourne")
  end

  teardown { Rails.cache = @original_cache }

  test "cleaning and maintenance shots are excluded but untitled and test shots stay" do
    titles = ["Cleaning cycle", "Flush", "Descale", "rinse", "Warm up", "WARMUP", "Preheat", "Test profile", nil, "", "Best Overall"]
    add_shots(titles.size, profile_title: ->(i) { titles[i] })

    assert_equal 4, brew.year_summary.shots
  end

  test "the previous year count uses the same zone and exclusions" do
    add_shots(1, start_time: Time.utc(2025, 12, 31, 12, 59))
    add_shots(1, start_time: Time.utc(2025, 6, 1), profile_title: "Flush")
    add_shots(1, start_time: Time.utc(2025, 7, 1))
    add_shots(1)

    summary = brew.year_summary

    assert_equal 1, summary.shots
    assert_equal 2, summary.previous_shots
  end

  test "year boundaries follow the user's zone" do
    add_shots(1, start_time: Time.utc(2025, 12, 31, 12, 59))
    add_shots(1, start_time: Time.utc(2025, 12, 31, 13, 30))
    add_shots(1, start_time: Time.utc(2026, 12, 31, 12, 59))
    add_shots(1, start_time: Time.utc(2026, 12, 31, 13, 0))

    assert_equal 2, brew.year_summary.shots
  end

  test "zone falls back to the current zone and then UTC" do
    @user.update!(timezone: "Nope/Zone")
    add_shots(1, start_time: Time.utc(2025, 12, 31, 23, 30))

    assert_nil brew.year_summary
    Current.timezone = ZONE
    assert_equal 1, YearlyBrew.new(@user, 2026).year_summary.shots
  end

  test "summary totals sanitise doses, yields and durations" do
    doses = ["18,5", "18.5g", "100", "0", "101", "abc", "-5", nil]
    yields = ["36", "2000", "2001", "0", "x", nil, "1,5", "500,5"]
    durations = [900, 901, 0, 30, nil, -3, 25.5, 10]
    add_shots(8, bean_weight: ->(i) { doses[i] }, drink_weight: ->(i) { yields[i] }, duration: ->(i) { durations[i] })

    summary = brew.year_summary

    assert_equal 8, summary.shots
    assert_in_delta 0.14, summary.kg_ground
    assert_equal 1, summary.bags_equivalent
    assert_in_delta 2.54, summary.litres
    assert_in_delta 0.27, summary.hours
  end

  test "bags equivalent is the kilos ground over a quarter kilo bag" do
    add_shots(10, bean_weight: "100")

    summary = brew.year_summary

    assert_equal 1.0, summary.kg_ground
    assert_equal 4, summary.bags_equivalent
  end

  test "joined year uses the card's zone" do
    @user.update!(created_at: Time.utc(2025, 12, 31, 20))
    add_shots(1)

    summary = brew.year_summary

    assert_equal 2026, summary.joined_year
    assert summary.first_year
  end

  test "summary counts local brew days and joined year" do
    @user.update!(created_at: Time.utc(2024, 5, 1))
    add_shots(1, start_time: local(6, 1, 0, 30))
    add_shots(1, start_time: local(6, 1, 23, 30))
    add_shots(1, start_time: local(6, 2, 9))

    summary = brew.year_summary

    assert_equal 2, summary.brew_days
    assert_equal 2024, summary.joined_year
    assert_not summary.first_year
    assert_nil summary.top_percent
  end

  test "joining after the year ends still counts as a first year" do
    @user.update!(created_at: Time.utc(2027, 1, 5))
    add_shots(1)

    summary = brew.year_summary

    assert_equal 2027, summary.joined_year
    assert summary.first_year
  end

  test "first year is true when the user joined that year" do
    @user.update!(created_at: Time.utc(2026, 2, 1))
    add_shots(1)

    assert brew.year_summary.first_year
  end

  test "top lists group names case-insensitively and show the most common spelling" do
    roasters = ["Banibeans", "banibeans", "Banibeans  ", "Unknown roaster", "", nil, "Other"]
    add_shots(roasters.size, bean_brand: ->(i) { roasters[i] })

    top = brew.top_roasters

    assert_equal 2, top.total
    assert_equal [["Banibeans", 3], ["Other", 1]], top.entries.map { [it.name, it.shots] }
  end

  test "top lists keep five entries and count all of them" do
    counts = [7, 6, 5, 4, 3, 2, 1]
    titles = counts.each_with_index.flat_map { |count, index| Array.new(count) { "Profile #{index}" } }
    add_shots(titles.size, profile_title: ->(i) { titles[i] })

    top = brew.top_profiles

    assert_equal 7, top.total
    assert_equal ["Profile 0", "Profile 1", "Profile 2", "Profile 3", "Profile 4"], top.entries.map(&:name)
    assert_equal [7, 6, 5, 4, 3], top.entries.map(&:shots)
  end

  test "coffees need a coffee name and placeholders are ignored" do
    add_shots(3, bean_brand: "Banibeans", bean_type: "Kenya")
    add_shots(1, bean_brand: "Banibeans", bean_type: "kenya")
    add_shots(2, bean_brand: "Banibeans", bean_type: nil)
    add_shots(2, bean_brand: "Banibeans", bean_type: "Unknown bean")

    coffees = brew.top_coffees

    assert_equal 1, coffees.total
    assert_equal ["Kenya", "Banibeans", 4], [coffees.entries.first.name, coffees.entries.first.roaster, coffees.entries.first.shots]
  end

  test "top grinder ignores the placeholder grinder" do
    add_shots(5, grinder_model: "grinder name")
    assert_nil brew.top_grinder

    add_shots(2, grinder_model: "Niche Zero")
    add_shots(1, grinder_model: "niche zero")
    grinder = YearlyBrew.new(@user, 2026).top_grinder

    assert_equal ["Niche Zero", 3], [grinder.name, grinder.shots]
  end

  test "house recipe is the style with the most shots" do
    add_shots(12, bean_weight: "15", drink_weight: "250")
    add_shots(11, bean_weight: "18", drink_weight: "36")
    add_shots(20, bean_weight: "18", drink_weight: "10")

    recipe = brew.house_recipe

    assert_equal [:filter, 12, 15.0, 250.0, 16.67], [recipe.style, recipe.shots, recipe.dose, recipe.yield_weight, recipe.ratio]
  end

  test "house recipe needs ten shots in the style" do
    add_shots(9, bean_weight: "18", drink_weight: "36")
    add_shots(5, bean_weight: "18", drink_weight: "108")

    assert_nil brew.house_recipe
  end

  test "house recipe style limits" do
    add_shots(10, bean_weight: "10", drink_weight: "40")
    assert_equal :espresso, brew.house_recipe.style

    @user.shots.delete_all
    add_shots(10, bean_weight: "10", drink_weight: "100")
    assert_equal :long, YearlyBrew.new(@user, 2026).house_recipe.style

    @user.shots.delete_all
    add_shots(10, bean_weight: "10", drink_weight: "101")
    assert_equal :filter, YearlyBrew.new(@user, 2026).house_recipe.style
  end

  test "house recipe reports medians and the duration range" do
    add_espresso_shots

    recipe = brew.house_recipe

    assert_equal [:espresso, 11, 18.0, 35.0, 1.94], [recipe.style, recipe.shots, recipe.dose, recipe.yield_weight, recipe.ratio]
    assert_equal [25.0, 22.5, 27.5], [recipe.duration, recipe.duration_low, recipe.duration_high]
  end

  test "house recipe times ignore zero and negative durations" do
    add_shots(10, bean_weight: "18", drink_weight: "36", duration: ->(i) { [-4, -3, -2, 0, 0, 0, 28, 28, 28, 28][i] })

    recipe = brew.house_recipe

    assert_equal [28.0, 28.0, 28.0], [recipe.duration, recipe.duration_low, recipe.duration_high]
  end

  test "best rated recipe uses shots at or above the 75th percentile enjoyment" do
    add_espresso_shots

    recipe = brew.best_rated_recipe

    assert_equal [:espresso, 3, 18.0, 39.0, 29.0, 79.0], [recipe.style, recipe.shots, recipe.dose, recipe.yield_weight, recipe.duration, recipe.enjoyment]
  end

  test "best rated recipe includes shots exactly at the 75th percentile" do
    add_shots(13, bean_weight: "18", drink_weight: "36", duration: 28, espresso_enjoyment: ->(i) { 70 + i })

    recipe = brew.best_rated_recipe

    assert_equal [4, 80.5], [recipe.shots, recipe.enjoyment]
  end

  test "best rated recipe is dropped when most shots share the top ratings" do
    add_shots(12, bean_weight: "18", drink_weight: "36", duration: 28, espresso_enjoyment: 80)

    assert_not_nil brew.house_recipe
    assert_nil brew.best_rated_recipe
  end

  test "best rated recipe may take up to half of the rated shots" do
    add_shots(6, bean_weight: "18", drink_weight: "36", duration: 28, espresso_enjoyment: 90)
    add_shots(6, bean_weight: "18", drink_weight: "36", duration: 28, espresso_enjoyment: 70)

    assert_equal 6, brew.best_rated_recipe.shots

    @user.shots.delete_all
    add_shots(7, bean_weight: "18", drink_weight: "36", duration: 28, espresso_enjoyment: 90)
    add_shots(5, bean_weight: "18", drink_weight: "36", duration: 28, espresso_enjoyment: 70)

    assert_nil YearlyBrew.new(@user, 2026).best_rated_recipe
  end

  test "the year summary and bag log run their queries once" do
    first = create_bag
    second = create_bag(archived_at: Time.utc(2026, 6, 1))
    add_shots(2, coffee_bag_id: first.id)
    add_shots(1, coffee_bag_id: second.id)
    yearly = brew
    yearly.year_summary
    yearly.bag_log

    assert_empty queries_during { [yearly.year_summary, yearly.bag_log] }
  end

  test "best rated recipe needs ten rated shots" do
    add_espresso_shots(rated: 9)

    assert_not_nil brew.house_recipe
    assert_nil brew.best_rated_recipe
  end

  test "roast age prefers the bag roast date over the typed one" do
    bag = create_bag(roast_date: Date.new(2026, 5, 20))
    add_shots(10, start_time: ->(i) { local(6, 1 + i) }, coffee_bag_id: bag.id, roast_date: "01.06.2026")

    age = brew.days_off_roast

    assert_equal [16.5, 10], [age.median_days, age.shots]
  end

  test "roast age parses typed dates in the user's format" do
    @user.update!(date_format: "yyyy.mm.dd")
    add_shots(10, start_time: ->(i) { local(6, 1 + i) }, roast_date: "2026.05.20")

    assert_equal 16.5, brew.days_off_roast.median_days
  end

  test "roast age ignores strings that are not full dates" do
    add_shots(9, start_time: ->(i) { local(6, 1 + i) }, roast_date: "20.05.2026")
    add_shots(1, roast_date: "9 weeks post roast")
    add_shots(1, roast_date: "May 2026")
    add_shots(1, roast_date: "")
    add_shots(1)

    assert_nil brew.days_off_roast
  end

  test "roast age subtracts freezer days" do
    bag = create_bag(roast_date: Date.new(2026, 5, 20), frozen_date: Date.new(2026, 6, 1), defrosted_date: Date.new(2026, 6, 4))
    add_shots(10, start_time: ->(i) { local(6, 1 + i) }, coffee_bag_id: bag.id)

    assert_equal 13.5, brew.days_off_roast.median_days
  end

  test "roast age keeps only 0 to 365 days" do
    roast_dates = ["01.06.2026", "01.06.2025", "02.06.2026", "31.05.2025"] + Array.new(8, "22.05.2026")
    add_shots(roast_dates.size, roast_date: ->(i) { roast_dates[i] })

    age = brew.days_off_roast

    assert_equal [10, 10.0], [age.shots, age.median_days]
  end

  test "origins split blends and fall back to the canonical coffee bag" do
    blend = create_bag(country: "Colombia, Ethiopia")
    kenya = create_bag(country: "Kenya")
    canonical = CanonicalCoffeeBag.create!(canonical_roaster: CanonicalRoaster.create!(name: "Roaster"), name: "Huila", country: "colombia")
    add_shots(3, coffee_bag_id: blend.id)
    add_shots(1, coffee_bag_id: kenya.id)
    add_shots(1, canonical_coffee_bag_id: canonical.id)

    origins = brew.origins

    assert_equal 3, origins.total
    assert_equal [["Colombia", 4], ["Ethiopia", 3], ["Kenya", 1]], origins.top.map { [it.name, it.shots] }
  end

  test "origins split on and, ampersand, slash and plus" do
    bag = create_bag(country: "Brazil and Peru & Kenya / Rwanda + Honduras")
    add_shots(2, coffee_bag_id: bag.id)

    assert_equal 5, brew.origins.total
    assert_equal 3, brew.origins.top.size
  end

  test "origins need two countries" do
    add_shots(3, coffee_bag_id: create_bag(country: "Kenya").id)

    assert_nil brew.origins
  end

  test "bag log counts brewed, finished and frozen bags in the year" do
    first = create_bag
    second = create_bag
    create_bag(archived_at: Time.utc(2026, 6, 1))
    create_bag(archived_at: Time.utc(2025, 6, 1))
    create_bag(frozen_date: Date.new(2026, 3, 1))
    create_bag(frozen_date: Date.new(2025, 3, 1))
    add_shots(2, coffee_bag_id: first.id)
    add_shots(1, coffee_bag_id: second.id)
    add_shots(1)

    log = brew.bag_log

    assert_equal [2, 1, 1], [log.brewed, log.finished, log.frozen]
  end

  test "bag log needs two bags brewed" do
    add_shots(3, coffee_bag_id: create_bag.id)

    assert_nil brew.bag_log
  end

  test "best rated picks the highest average with at least three rated shots" do
    add_rated("Sweet", [90, 92, 88, 90], roaster: "R1")
    add_shots(10, profile_title: "Sweet", bean_brand: "R1", espresso_enjoyment: 0)
    add_rated("Plain", [80] * 12)
    add_rated("Lucky", [99, 99])
    add_rated("Steady", [90] * 6, roaster: "R2")
    add_shots(5, profile_title: "Unrated", espresso_enjoyment: 0)

    best = brew.best_rated

    assert_equal ["Steady", 90, 6], [best.profile.name, best.profile.average, best.profile.rated_shots]
    assert_equal ["R2", 90, 6], [best.roaster.name, best.roaster.average, best.roaster.rated_shots]
    assert_nil best.coffee
    assert_nil best.origin
  end

  test "best rated needs twenty rated shots" do
    add_rated("Plain", [80] * 19)
    add_shots(5, espresso_enjoyment: 0)
    assert_nil brew.best_rated

    add_rated("Plain", [80])
    assert_not_nil YearlyBrew.new(@user, 2026).best_rated
  end

  test "enjoyment above 100 is ignored" do
    add_rated("Plain", [80] * 19 + [101])
    assert_nil brew.best_rated

    add_rated("Plain", [100])
    assert_not_nil YearlyBrew.new(@user, 2026).best_rated
  end

  test "best rated origin uses blend countries" do
    bag = create_bag(country: "Colombia & Ethiopia")
    add_shots(20, coffee_bag_id: bag.id, espresso_enjoyment: 85)

    best = brew.best_rated

    assert_equal ["Colombia", 85, 20], [best.origin.name, best.origin.average, best.origin.rated_shots]
  end

  test "palate averages each attribute over shots where it is present" do
    add_shots(10, fragrance: 8, acidity: ->(i) { 12 + i if i < 4 })

    palate = brew.palate

    assert_equal 10, palate.shots
    assert_equal({fragrance: 8.0, acidity: 13.5}, palate.averages)
  end

  test "palate leaves out attributes nobody rated" do
    add_shots(12, flavor: 9, fragrance: 0, acidity: 0, sweetness: 0)

    palate = brew.palate

    assert_equal 12, palate.shots
    assert_equal({flavor: 9.0}, palate.averages)
  end

  test "palate averages only the positive values of an attribute" do
    add_shots(20, flavor: ->(i) { (i < 10) ? 10 : 0 })

    assert_equal({flavor: 10.0}, brew.palate.averages)
  end

  test "palate needs ten tasted shots" do
    add_shots(9, fragrance: 8)
    add_shots(5)

    assert_nil brew.palate
  end

  test "palate ignores shots where every attribute is zero" do
    add_shots(9, fragrance: 8)
    add_shots(5, fragrance: 0, acidity: 0)

    assert_nil brew.palate

    add_shots(1, fragrance: 8)

    assert_equal 10, YearlyBrew.new(@user, 2026).palate.shots
  end

  test "rhythm uses local hours, dates and weekdays" do
    days = (1..10).map { local(6, it, 8) }
    days += [local(6, 20, 7), local(6, 20, 9), local(6, 20, 20)]
    days += [1, 3, 5, 7, 9, 11, 13].map { local(7, it, 8) }
    add_shots(days.size, start_time: ->(i) { days[i] })

    rhythm = brew.rhythm

    assert_equal 20, rhythm.shots
    assert_equal [8, 17], [rhythm.peak_hour, rhythm.hours[8]]
    assert_equal [1, 1, 1], rhythm.hours.values_at(7, 9, 20)
    assert_equal [3, 3, 3, 2, 2, 5, 2], rhythm.weekdays
    assert_equal :saturday, rhythm.peak_weekday
    assert_equal [10, Date.new(2026, 6, 1), Date.new(2026, 6, 10)], [rhythm.streak_days, rhythm.streak_from, rhythm.streak_to]
    assert_equal [Date.new(2026, 6, 20), 3], [rhythm.biggest_day, rhythm.biggest_day_shots]
    assert_in_delta 0.9, rhythm.early_share
    assert_in_delta 0.05, rhythm.evening_share
    assert_in_delta 0.35, rhythm.weekend_share
  end

  test "rhythm shares respect hour boundaries" do
    hours = [4, 4, 4, 4, 8, 8, 8, 8, 9, 9, 16, 16, 17, 17, 23, 23, 0, 0, 3, 3]
    days = spread_days(20)
    add_shots(20, start_time: ->(i) { local_at(days[i], hours[i]) })

    rhythm = brew.rhythm

    assert_in_delta 0.4, rhythm.early_share
    assert_in_delta 0.4, rhythm.evening_share
    assert_in_delta 0.0, rhythm.weekend_share
  end

  test "rhythm needs twenty shots" do
    add_shots(19)

    assert_nil brew.rhythm
  end

  test "persona needs twenty shots" do
    add_shots(19)

    assert_nil brew.persona
  end

  test "machine persona is for the top five percent of brewers" do
    create_list(:user, 19).each { add_shots(1, user: it) }
    add_shots(20)

    persona = brew.persona

    assert_equal :machine, persona.key
    assert_equal({shots: 20, top_percent: 5}, persona.stats)
  end

  test "machine beats explorer" do
    create_list(:user, 19).each { add_shots(1, user: it) }
    add_shots(20, bean_type: ->(i) { "Coffee #{i}" })

    assert_equal :machine, brew.persona.key
  end

  test "explorer persona" do
    add_shots(20, bean_type: ->(i) { "Coffee #{i}" }, bean_brand: ->(i) { "Roaster #{i % 4}" })

    persona = brew.persona

    assert_equal :explorer, persona.key
    assert_equal({coffees: 20, roasters: 4}, persona.stats)
  end

  test "explorer beats tinkerer" do
    add_shots(20, bean_type: ->(i) { "Coffee #{i}" }, profile_title: ->(i) { "Profile #{i}" })

    assert_equal :explorer, brew.persona.key
  end

  test "tinkerer persona" do
    add_shots(20, profile_title: ->(i) { "Profile #{i % 15}" }, start_time: ->(i) { local(6, 1 + i, 12) })

    persona = brew.persona

    assert_equal :tinkerer, persona.key
    assert_equal 15, persona.stats[:profiles]
    assert_in_delta 0.1, persona.stats[:top_profile_share]
  end

  test "tinkerer beats ritualist" do
    add_shots(60, profile_title: ->(i) { "Profile #{i % 15}" }, start_time: ->(i) { local_at(Date.new(2026, 3, 1) + i, 12) })

    assert_equal :tinkerer, brew.persona.key
  end

  test "ritualist persona" do
    add_shots(60, start_time: ->(i) { local_at(Date.new(2026, 3, 1) + i, 12) })

    persona = brew.persona

    assert_equal :ritualist, persona.key
    assert_equal({streak_days: 60, brew_days: 60}, persona.stats)
  end

  test "a streak of 59 days is not a ritual" do
    add_shots(59, start_time: ->(i) { local_at(Date.new(2026, 3, 1) + i, 12) })

    assert_equal :regular, brew.persona.key
  end

  test "ritualist beats night owl" do
    add_shots(60, start_time: ->(i) { local_at(Date.new(2026, 3, 1) + i, 21) })

    assert_equal :ritualist, brew.persona.key
  end

  test "night owl persona" do
    days = spread_days(20)
    add_shots(20, start_time: ->(i) { local_at(days[i], 20) })

    persona = brew.persona

    assert_equal :night_owl, persona.key
    assert_equal({share: 1.0, peak_hour: 20}, persona.stats)
  end

  test "night owl beats weekend barista" do
    add_shots(20, start_time: ->(i) { local_at(saturdays[i], 20) })

    assert_equal :night_owl, brew.persona.key
  end

  test "weekend barista persona" do
    add_shots(20, start_time: ->(i) { local_at(saturdays[i], 12) })

    persona = brew.persona

    assert_equal :weekend_barista, persona.key
    assert_equal({share: 1.0, peak_weekday: :saturday}, persona.stats)
  end

  test "weekend barista beats early bird" do
    add_shots(20, start_time: ->(i) { local_at(saturdays[i], 6) })

    assert_equal :weekend_barista, brew.persona.key
  end

  test "early bird persona" do
    days = spread_days(20)
    add_shots(20, start_time: ->(i) { local_at(days[i], 6) })

    persona = brew.persona

    assert_equal :early_bird, persona.key
    assert_equal({share: 1.0, peak_hour: 6}, persona.stats)
  end

  test "regular persona" do
    days = spread_days(20)
    add_shots(20, start_time: ->(i) { local_at(days[i], 12) })

    persona = brew.persona

    assert_equal :regular, persona.key
    assert_equal({brew_days: 20, shots_per_brew_day: 1.0}, persona.stats)
  end

  test "an empty year returns nil for every part" do
    empty = brew

    assert_nil empty.year_summary
    assert_nil empty.top_profiles
    assert_nil empty.top_roasters
    assert_nil empty.top_coffees
    assert_nil empty.house_recipe
    assert_nil empty.best_rated_recipe
    assert_nil empty.days_off_roast
    assert_nil empty.top_grinder
    assert_nil empty.origins
    assert_nil empty.bag_log
    assert_nil empty.best_rated
    assert_nil empty.palate
    assert_nil empty.rhythm
    assert_nil empty.persona
  end

  test "existing methods keep their behaviour" do
    create(:shot, user: @user, start_time: Time.utc(2026, 3, 1, 10), profile_title: "Adaptive", bean_brand: "Banibeans", bean_type: "Kenya", espresso_enjoyment: 80, bean_weight: "18", drink_weight: "36", duration: 30)
    create(:shot, user: @user, start_time: Time.utc(2026, 3, 1, 12), profile_title: "Adaptive", bean_brand: "Banibeans", bean_type: "Kenya", espresso_enjoyment: 90)
    create(:shot, user: @user, start_time: Time.utc(2026, 3, 2, 12), profile_title: "Other", espresso_enjoyment: 0)
    create(:shot, user: @user, start_time: Time.utc(2025, 3, 2, 12))

    assert_equal 3, brew.shots_count
    assert_equal 1, brew.shots_count(:past)
    assert_equal 2, brew.brew_days_count
    assert_equal 2, brew.longest_streak_days
    assert_equal "Adaptive (2 shots)", brew.most_used_profile
    assert_equal "Banibeans (2 shots)", brew.favorite_roaster
    assert_equal "Banibeans Kenya (2 shots)", brew.most_brewed_coffee
    assert_equal 85.0, brew.average_enjoyment
    assert_equal 0.5, brew.time_brewed
    assert_equal 0.02, brew.amount_beans_used
    assert_equal 0.04, brew.amount_brewed
  end

  private

  def queries_during(&)
    queries = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, payload| queries << payload[:sql] unless payload[:name] == "SCHEMA" }
    yield
    queries
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  def brew
    YearlyBrew.new(@user, 2026)
  end

  def local(month, day, hour = 8, minute = 0)
    ZONE.local(2026, month, day, hour, minute).utc
  end

  def local_at(date, hour)
    ZONE.local(date.year, date.month, date.day, hour).utc
  end

  def spread_days(count)
    (Date.new(2026, 6, 1)..).lazy.select { [1, 3, 5].include?(it.cwday) }.first(count)
  end

  def saturdays
    @saturdays ||= (Date.new(2026, 6, 6)..).step(7).first(20)
  end

  def add_shots(count = 1, user: @user, **attributes)
    rows = Array.new(count) do |index|
      values = attributes.transform_values { it.respond_to?(:call) ? it.call(index) : it }
      {user_id: user.id, sha: SecureRandom.uuid, start_time: local(6, 1), created_at: Time.utc(2026, 6, 1)}.merge(SHOT_DEFAULTS).merge(values)
    end

    Shot.insert_all(rows) # rubocop:disable Rails/SkipsModelValidations
  end

  def add_espresso_shots(rated: 11)
    add_shots(11, bean_weight: "18", drink_weight: ->(i) { (30 + i).to_s }, duration: ->(i) { 20 + i }, espresso_enjoyment: ->(i) { 70 + i if i >= 11 - rated })
  end

  def add_rated(profile, ratings, roaster: nil)
    add_shots(ratings.size, profile_title: profile, bean_brand: roaster, espresso_enjoyment: ->(i) { ratings[i] })
  end

  def create_bag(**attributes)
    create(:coffee_bag, roaster: Roaster.find_by(user: @user) || create(:roaster, user: @user), name: "Bag #{SecureRandom.hex(3)}", **attributes)
  end
end
