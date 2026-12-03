require "test_helper"

class YearlyBrewHelperTest < ActionView::TestCase
  Brew = Struct.new(:year_summary, :top_profiles, :top_roasters, :top_coffees, :house_recipe, :best_rated_recipe, :days_off_roast, :top_grinder, :origins, :bag_log, :best_rated, :palate, :rhythm, :persona, keyword_init: true) do
    def year = 2026

    def community = Struct.new(:total_shots, :brewers).new(1_040_000, 3781)
  end

  PERSONAS = {
    machine: {shots: 9716, top_percent: 1},
    explorer: {coffees: 25, roasters: 8},
    tinkerer: {profiles: 16, top_profile_share: 0.17},
    ritualist: {streak_days: 70, brew_days: 200},
    night_owl: {share: 0.62, peak_hour: 20},
    weekend_barista: {share: 0.5, peak_weekday: :saturday},
    early_bird: {share: 0.6, peak_hour: 7},
    regular: {brew_days: 90, shots_per_brew_day: 2.5}
  }.freeze

  setup do
    @original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
  end

  teardown { Rails.cache = @original_cache }

  test "no data means no cards" do
    assert_equal [], cards_2026(Brew.new)
  end

  test "a full year comes in order with the summary last" do
    assert_equal %w[cover rhythm top brewing shelf taste persona summary], cards_2026(full_brew).pluck(:id)
  end

  test "cards have no eyebrow and titles without the year" do
    cards = cards_2026(full_brew)

    assert cards.none? { it.key?(:eyebrow) }
    assert_equal [nil, "Daily rhythm", "On repeat", "Behind the bar", "Coffee shelf", "What tasted best", nil, nil], cards.pluck(:title)
    assert cards.pluck(:title).compact.none? { it.include?("2026") }
  end

  test "the product name never appears in card data" do
    PERSONAS.each do |key, stats|
      json = cards_2026(full_brew(persona: YearlyBrew::Persona::Result.new(key:, stats:))).to_json

      assert_no_match(/visualizer/i, json, key)
    end
  end

  test "card wording never addresses or refers to a person" do
    PERSONAS.each do |key, stats|
      json = cards_2026(full_brew(persona: YearlyBrew::Persona::Result.new(key:, stats:))).to_json.sub("See you in 2027", "")

      assert_no_match(/\b(you|your|yours|their|they|them)\b/i, json, key)
    end
  end

  test "cover shows the hero, rank, change and stats" do
    card = cards_by_id(Brew.new(year_summary: summary(shots: 1234, previous_shots: 1000, top_percent: 5)))["cover"]
    cover = card[:blocks].first

    assert_nil card[:title]
    assert_equal %w[Extracted 2026], cover[:wordmark]
    assert_equal ["1,234", "shots pulled", "Top 5% of 3,781 brewers", "+234 vs 2025"], cover.values_at(:value, :label, :rank, :change)
    assert_equal [{label: "brew days", value: "220"}, {label: "kg ground", value: "22.5", note: "~90 bags"}, {label: "litres in the cup", value: "40.3"}, {label: "hours extracting", value: "12.5"}], cover[:stats]
  end

  test "cover falls back to one of the brewers and hides the change without a previous year" do
    cover = cards_by_id(Brew.new(year_summary: summary(shots: 955, previous_shots: 0)))["cover"][:blocks].first
    decline = cards_by_id(Brew.new(year_summary: summary(shots: 955, previous_shots: 1000)))["cover"][:blocks].first

    assert_equal "One of 3,781 brewers", cover[:rank]
    assert_not cover.key?(:change)
    assert_equal "−45 vs 2025", decline[:change]
  end

  test "stamp says rookie year for a first year and the year number otherwise" do
    rookie = cards_by_id(Brew.new(year_summary: summary(first_year: true, joined_year: 2026)))["cover"][:blocks].first
    veteran = cards_by_id(Brew.new(year_summary: summary(joined_year: 2021)))["cover"][:blocks].first
    second = cards_by_id(Brew.new(year_summary: summary(joined_year: 2025)))["cover"][:blocks].first

    assert_equal ["ROOKIE YEAR", "YEAR 6", "YEAR 2"], [rookie[:stamp], veteran[:stamp], second[:stamp]]
  end

  test "labels agree with a count of one" do
    year = cards_by_id(Brew.new(year_summary: summary(shots: 1, brew_days: 1, kg_ground: 1.0, bags_equivalent: 4, litres: 1.0, hours: 1.0), rhythm: rhythm(streak_days: 3)))
    log = YearlyBrew::Recap::BagLog.new(brewed: 1, finished: 1, frozen: 1)
    shelf = cards_by_id(Brew.new(bag_log: log))["shelf"]
    explorer = persona_block(:explorer, coffees: 1, roasters: 1)
    regular = persona_block(:regular, brew_days: 1, shots_per_brew_day: 1.0)

    assert_equal "shot pulled", year["cover"][:blocks].first[:label]
    assert_equal ["brew day", "kg ground", "litre in the cup", "hour extracting"], year["cover"][:blocks].first[:stats].pluck(:label)
    assert_equal "brew day", year["summary"][:blocks].first[:items].first[:label]
    assert_equal ["bag brewed", "bag finished", "bag frozen"], shelf[:blocks].first[:items].pluck(:label)
    assert_equal "coffee", explorer[:main][:label]
    assert_equal "roaster", explorer[:stats].first[:label]
    assert_equal "brew day", regular[:stats].first[:label]
  end

  test "large decimals take the plural" do
    big = cards_by_id(Brew.new(year_summary: summary(litres: 1234.5, hours: 1001.0)))["cover"][:blocks].first[:stats].pluck(:label)
    one = cards_by_id(Brew.new(year_summary: summary(litres: 1.04, hours: 2.5)))["cover"][:blocks].first[:stats].pluck(:label)

    assert_includes big, "litres in the cup"
    assert_includes big, "hours extracting"
    assert_includes one, "litre in the cup"
    assert_includes one, "hours extracting"
  end

  test "tiles that would display as zero are left out" do
    brew = Brew.new(year_summary: summary(kg_ground: 0.04, bags_equivalent: 0, litres: 0.03, hours: 0.04))
    cards = cards_by_id(brew)

    assert_equal ["brew days"], cards["cover"][:blocks].first[:stats].pluck(:label)
    assert_equal ["brew days"], cards["summary"][:blocks].first[:items].pluck(:label)
    assert_not_includes cards["summary"].to_json, "kg ground"
  end

  test "rhythm card has hour bars and stats, with a streak only from three days" do
    card = cards_by_id(Brew.new(rhythm: rhythm(streak_days: 12)))["rhythm"]
    short = cards_by_id(Brew.new(rhythm: rhythm(streak_days: 2)))["rhythm"]

    assert_equal 24, card[:blocks].first[:values].size
    assert_equal 7, card[:blocks].first[:highlight]
    assert_equal [{label: "peak hour", value: "07:00"}, {label: "busiest weekday", value: "Monday"}, {label: "longest streak", value: "12 days", note: "Mar 3 – Mar 14"}, {label: "biggest day", value: "Apr 23", note: "9 shots"}], card[:blocks].second[:items]
    assert_equal ["peak hour", "busiest weekday", "biggest day"], short[:blocks].second[:items].pluck(:label)
  end

  test "top card lists profiles and coffees only, with five rows alone and four together" do
    alone = cards_by_id(Brew.new(top_profiles: top_list(12), top_roasters: top_list(8), top_coffees: top_list(1)))["top"]
    both = cards_by_id(Brew.new(top_profiles: top_list(12), top_coffees: top_list(6, roaster: "Banibeans")))["top"]

    assert_equal [5], alone[:blocks].map { it[:rows].size }
    assert_equal ["Profiles · 12"], alone[:blocks].pluck(:heading)
    assert_equal [4, 4], both[:blocks].map { it[:rows].size }
    assert_equal ["Profiles · 12", "Coffees · 6"], both[:blocks].pluck(:heading)
    assert_equal({name: "Entry 0", secondary: "Banibeans", value: "100"}, both[:blocks].last[:rows].first)
  end

  test "top rows carry bare numbers and the unit once per list" do
    block = cards_by_id(Brew.new(top_profiles: top_list(12)))["top"][:blocks].first

    assert_equal "shots", block[:unit]
    assert block[:rows].all? { it[:value].match?(/\A[\d,]+\z/) }
    assert_not_includes block[:rows].to_json, "shots"
  end

  test "top card disappears without two entries in a list" do
    assert_nil cards_by_id(Brew.new(top_profiles: top_list(1), top_roasters: top_list(9), top_coffees: top_list(1)))["top"]
  end

  test "brewing card has the recipe hero, stats, best recipe and extras" do
    recipe = YearlyBrew::Brewing::Recipe.new(style: :espresso, shots: 40, dose: 18.0, yield_weight: 36.5, ratio: 2.14, duration: 28.0, duration_low: 25.0, duration_high: 32.0)
    best = YearlyBrew::Brewing::BestRecipe.new(style: :espresso, shots: 5, dose: 18.0, yield_weight: 39.0, duration: 29.0, enjoyment: 79.4)
    card = cards_by_id(Brew.new(house_recipe: recipe, best_rated_recipe: best, days_off_roast: YearlyBrew::Brewing::RoastAge.new(median_days: 16.5, shots: 50), top_grinder: YearlyBrew::Brewing::Grinder.new(name: "Niche Zero", shots: 1234)))["brewing"]

    assert_equal({kind: "hero", value: "18 g → 36.5 g", label: "espresso house recipe"}, card[:blocks][0])
    assert_equal [{label: "ratio", value: "1:2.1"}, {label: "median time", value: "28 s"}, {label: "most shots", value: "25–32 s"}], card[:blocks][1][:items]
    assert_equal({kind: "ranked", heading: "Best-rated recipe", unit: "/100", numbered: false, rows: [{name: "18 g → 39 g in 29 s", secondary: "5 top-rated shots", value: "79"}]}, card[:blocks][2])
    assert_equal [{label: "typical days off roast", value: "16.5"}, {label: "top grinder", value: "Niche Zero", note: "1,234 shots"}], card[:blocks][3][:items]
    assert_equal ["stats"], cards_by_id(Brew.new(top_grinder: YearlyBrew::Brewing::Grinder.new(name: "Niche Zero", shots: 3)))["brewing"][:blocks].pluck(:kind)
  end

  test "shelf puts roasters first with five rows alone, four with one other section, three with both" do
    origins = YearlyBrew::Recap::Origins.new(total: 24, top: entries(3))
    log = YearlyBrew::Recap::BagLog.new(brewed: 12, finished: 0, frozen: 2)
    alone = cards_by_id(Brew.new(top_roasters: top_list(8)))["shelf"]
    one = cards_by_id(Brew.new(top_roasters: top_list(8), origins:))["shelf"]
    both = cards_by_id(Brew.new(top_roasters: top_list(8), origins:, bag_log: log))["shelf"]

    assert_equal [5], alone[:blocks].map { it[:rows].size }
    assert_equal ["Roasters · 8"], alone[:blocks].pluck(:heading)
    assert_equal [4, 3], one[:blocks].map { it[:rows].size }
    assert_equal ["Roasters · 8", "Origins · 24", nil], both[:blocks].pluck(:heading)
    assert_equal [3, 3], both[:blocks].first(2).map { it[:rows].size }
    assert_equal ["bags brewed", "bags frozen"], both[:blocks].last[:items].pluck(:label)
  end

  test "shelf shows for any one section and is dropped without data" do
    assert_equal ["stats"], cards_by_id(Brew.new(bag_log: YearlyBrew::Recap::BagLog.new(brewed: 3, finished: 0, frozen: 0)))["shelf"][:blocks].pluck(:kind)
    assert_nil cards_by_id(Brew.new(top_roasters: top_list(1)))["shelf"]
    assert_nil cards_by_id(Brew.new)["shelf"]
  end

  test "taste card lists favourites with the unit once and palate bars" do
    favorite = ->(name, roaster = nil) { YearlyBrew::Taste::Favorite.new(name:, roaster:, average: 82, rated_shots: 9) }
    best = YearlyBrew::Taste::BestRated.new(profile: favorite.("Londinium"), roaster: favorite.("Sey"), coffee: favorite.("Kamvara", "Banibeans"), origin: nil)
    averages = Shot::TASTING_ASSESSMENT_ATTRIBUTES.index_with.with_index { |_, index| (index == 5) ? 14.0 : 7.5 }
    card = cards_by_id(Brew.new(best_rated: best, palate: YearlyBrew::Taste::Palate.new(shots: 12, averages:)))["taste"]

    assert_equal "/100", card[:blocks].first[:unit]
    assert_equal [["Kamvara", "Coffee · Banibeans", "82"], ["Sey", "Roaster", "82"], ["Londinium", "Profile", "82"]], card[:blocks].first[:rows].map { it.values_at(:name, :secondary, :value) }
    assert_equal({kind: "bars", heading: "Palate · out of 15", labels: Shot::TASTING_ASSESSMENT_ATTRIBUTES.map { it.to_s.capitalize }, values: averages.values, max: 15, horizontal: true, highlight: 5}, card[:blocks].second)
  end

  test "every persona has a collectible number, a main number and copy" do
    assert_equal PERSONAS.keys, YearlyBrewHelper::PERSONAS_2026.keys
    mains = {machine: ["Top 1%", "of all brewers"], explorer: %w[25 coffees], tinkerer: %w[16 profiles], ritualist: ["70", "days in a row"], night_owl: ["62%", "between 17:00 and 04:00"], weekend_barista: ["50%", "on weekends"], early_bird: ["60%", "between 04:00 and 09:00"], regular: ["2.5", "shots per brew day"]}

    PERSONAS.each_with_index do |(key, stats), index|
      card = cards_by_id(full_brew(persona: YearlyBrew::Persona::Result.new(key:, stats:)))["persona"]
      block = card[:blocks].first

      assert_nil card[:title], key
      assert_equal "No. #{format("%02d", index + 1)} of 08", block[:number], key
      assert_equal index + 1, block[:index], key
      assert_equal mains[key], block[:main].values_at(:value, :label), key
      assert block[:name].start_with?("The "), key
      assert block[:line].present?, key
      assert_includes 1..3, block[:stats].size, key
    end
  end

  test "persona rows with a zero value are left out" do
    explorer = persona_block(:explorer, coffees: 25, roasters: 0)

    assert_equal ["shots pulled"], explorer[:stats].pluck(:label)
  end

  test "the long recipe style reads as a long-shot house recipe" do
    recipe = YearlyBrew::Brewing::Recipe.new(style: :long, shots: 40, dose: 15.0, yield_weight: 90.0, ratio: 6.0, duration: 40.0, duration_low: 35.0, duration_high: 45.0)
    labels = %i[espresso long filter].map { |style| cards_by_id(Brew.new(house_recipe: recipe.with(style:)))["brewing"][:blocks].first[:label] }

    assert_equal ["espresso house recipe", "long-shot house recipe", "filter house recipe"], labels
  end

  test "card text only uses characters the shipped fonts have, plus the arrow drawn as a vector" do
    json = cards_2026(full_brew).to_json

    assert_empty json.scan(/[^\x00-\x7F]/).uniq - ["→", "·", "–", "−"]
    assert_not_includes json, "≈"
  end

  test "letter shots floor to at most two decimals in millions and show exact counts below a million" do
    community = ->(shots) { Struct.new(:total_shots, :brewers, :all_time_users, :all_time_shots).new(shots, 1, 1, 1) }
    shots = ->(count) { letter_2026(Struct.new(:year, :community, :previous_community).new(2026, community.(count), community.(1)))[:shots] }

    assert_equal "1.03 million", shots.(1_034_827)
    assert_equal "1.03 million", shots.(1_039_999)
    assert_equal "1.1 million", shots.(1_100_000)
    assert_equal "1 million", shots.(1_000_000)
    assert_equal "990,000", shots.(990_000)
    assert_equal "50,000", shots.(50_000)
  end

  test "persona rows are formatted" do
    owl = persona_block(:night_owl, **PERSONAS[:night_owl])

    assert_equal "The Night Owl", owl[:name]
    assert_equal [{label: "peak hour", value: "20:00"}, {label: "shots pulled", value: "1,234"}], owl[:stats]
  end

  test "summary is a receipt without a title" do
    card = cards_by_id(full_brew)["summary"]
    receipt = card[:blocks].first

    assert_nil card[:title]
    assert_equal "receipt", receipt[:kind]
    assert_equal "Extracted 2026", receipt[:header]
    assert_equal "The Regular", receipt[:barista]
    assert_equal "See you in 2027", receipt[:footer]
    assert_not receipt.key?(:barcode)
    assert_equal({label: "total", value: "1,234 shots"}, receipt[:total])
    assert_equal ["brew days", "top profile", "top coffee", "kg ground", "longest streak", "top grinder"], receipt[:items].pluck(:label)
    assert_equal [220, "Entry 0", "Entry 0", "22.5", "12 days", "Niche Zero"], receipt[:items].pluck(:value).map { it.to_s.match?(/\A\d+\z/) ? it.to_i : it }
  end

  test "receipt skips what is missing but always exists with shots" do
    receipt = cards_by_id(Brew.new(year_summary: summary(kg_ground: 0.0), rhythm: rhythm(streak_days: 2)))["summary"][:blocks].first

    assert_equal ["brew days"], receipt[:items].pluck(:label)
    assert_not receipt.key?(:barista)
  end

  test "receipt streak needs three days" do
    two = cards_by_id(Brew.new(year_summary: summary, rhythm: rhythm(streak_days: 2)))["summary"][:blocks].first[:items].pluck(:label)
    three = cards_by_id(Brew.new(year_summary: summary, rhythm: rhythm(streak_days: 3)))["summary"][:blocks].first[:items].pluck(:label)

    assert_not_includes two, "longest streak"
    assert_includes three, "longest streak"
  end

  test "real cards never contain the name, email or slug" do
    user = create(:user, :premium, :public, name: "Zed Brewer", timezone: "UTC")
    rows = Array.new(25) { |index| {user_id: user.id, sha: SecureRandom.uuid, start_time: Time.utc(2026, 6, 1 + index, 21), created_at: Time.utc(2026, 6, 1 + index, 21), profile_title: "Profile #{index % 3}", bean_brand: "Roaster", bean_type: "Coffee #{index % 4}", bean_weight: "18", drink_weight: "36", duration: 28.0, espresso_enjoyment: 80} }
    Shot.insert_all(rows) # rubocop:disable Rails/SkipsModelValidations

    cards = cards_2026(YearlyBrew.new(user, 2026))

    assert_includes cards.pluck(:id), "rhythm"
    assert_equal "The Night Owl", cards.find { it[:id] == "persona" }[:blocks].first[:name]
    assert user.slug.present?
    [user.name, user.email, user.slug].each { assert_not_includes cards.to_json, it }
  end

  private

  def cards_by_id(brew)
    cards_2026(brew).index_by { it[:id] }
  end

  def persona_block(key, **stats)
    cards_by_id(full_brew(persona: YearlyBrew::Persona::Result.new(key:, stats:)))["persona"][:blocks].first
  end

  def summary(**overrides)
    YearlyBrew::Recap::Summary.new(**{shots: 1234, previous_shots: 0, brew_days: 220, kg_ground: 22.5, bags_equivalent: 90, litres: 40.3, hours: 12.5, joined_year: 2021, first_year: false, top_percent: nil}.merge(overrides))
  end

  def entries(count, roaster: nil)
    Array.new(count) { |index| YearlyBrew::Recap::Entry.new(name: "Entry #{index}", roaster:, shots: 100 / (index + 1)) }
  end

  def top_list(total, roaster: nil)
    YearlyBrew::Recap::TopList.new(entries: entries([total, 6].min, roaster:), total:)
  end

  def rhythm(streak_days:)
    YearlyBrew::Rhythm::Pattern.new(shots: 100, hours: Array.new(24) { |hour| hour == 7 ? 40 : 2 }, peak_hour: 7, weekdays: [20, 10, 10, 10, 10, 20, 20], peak_weekday: :monday, streak_days:, streak_from: Date.new(2026, 3, 3), streak_to: Date.new(2026, 3, 14), biggest_day: Date.new(2026, 4, 23), biggest_day_shots: 9, early_share: 0.5, evening_share: 0.1, weekend_share: 0.4)
  end

  def full_brew(**overrides)
    favorite = YearlyBrew::Taste::Favorite.new(name: "Kamvara", roaster: "Banibeans", average: 82, rated_shots: 9)

    Brew.new(
      year_summary: summary(previous_shots: 1000, top_percent: 5),
      top_profiles: top_list(12),
      top_roasters: top_list(8),
      top_coffees: top_list(6, roaster: "Banibeans"),
      house_recipe: YearlyBrew::Brewing::Recipe.new(style: :espresso, shots: 40, dose: 18.0, yield_weight: 36.5, ratio: 2.14, duration: 28.0, duration_low: 25.0, duration_high: 32.0),
      best_rated_recipe: YearlyBrew::Brewing::BestRecipe.new(style: :espresso, shots: 5, dose: 18.0, yield_weight: 39.0, duration: 29.0, enjoyment: 79.4),
      days_off_roast: YearlyBrew::Brewing::RoastAge.new(median_days: 16.5, shots: 50),
      top_grinder: YearlyBrew::Brewing::Grinder.new(name: "Niche Zero", shots: 1234),
      origins: YearlyBrew::Recap::Origins.new(total: 24, top: entries(3)),
      bag_log: YearlyBrew::Recap::BagLog.new(brewed: 12, finished: 3, frozen: 2),
      best_rated: YearlyBrew::Taste::BestRated.new(profile: favorite, roaster: favorite, coffee: favorite, origin: favorite),
      palate: YearlyBrew::Taste::Palate.new(shots: 12, averages: Shot::TASTING_ASSESSMENT_ATTRIBUTES.index_with(7.5)),
      rhythm: rhythm(streak_days: 12),
      persona: YearlyBrew::Persona::Result.new(key: :regular, stats: PERSONAS[:regular]),
      **overrides
    )
  end
end
