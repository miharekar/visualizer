module YearlyBrew::Dataset
  prepend MemoWise
  include DateParseable

  COLUMNS = %i[id start_time profile_title bean_brand bean_type grinder_model bean_weight drink_weight duration espresso_enjoyment roast_date coffee_bag_id canonical_coffee_bag_id].freeze
  IGNORED_NAMES = ["unknown profile", "unknown roaster", "unknown bean", "grinder name"].freeze
  NUMBER = /\A\s*(\d+(?:[.,]\d+)?)/
  NUMERIC_DATE = /\A\s*\d{1,4}[.\/-]\d{1,2}[.\/-]\d{1,4}\s*\z/
  COUNTRY_SEPARATOR = /\s*(?:,|&|\/|\+|\band\b)\s*/i
  MAX_DOSE = 100
  MAX_YIELD = 2000
  MAX_DURATION = 900

  Row = Data.define(:shot, :time, :dose, :yield_weight, :duration, :enjoyment, :profile, :roaster, :coffee, :grinder) do
    def date
      time.to_date
    end

    delegate :hour, to: :time

    delegate :coffee_bag, to: :shot

    def countries
      coffee_bag&.country.presence || shot.canonical_coffee_bag&.country
    end
  end

  Group = Data.define(:name, :roaster, :rows)

  memo_wise def zone
    ActiveSupport::TimeZone[user.timezone.to_s] || Current.timezone || ActiveSupport::TimeZone["UTC"]
  end

  private

  def year_range(target = year)
    zone.local(target)...zone.local(target + 1)
  end

  memo_wise def rows
    scope = YearlyBrew.without_cleaning(user.shots.where(start_time: year_range))

    scope.select(*COLUMNS, *Shot::TASTING_ASSESSMENT_ATTRIBUTES).preload(:coffee_bag, :canonical_coffee_bag).order(:start_time).map { build_row(it) }
  end

  memo_wise def brew_days
    rows.map(&:date).uniq.size
  end

  def build_row(shot)
    Row.new(
      shot:,
      time: shot.start_time.in_time_zone(zone),
      dose: valid_weight(shot.bean_weight, MAX_DOSE),
      yield_weight: valid_weight(shot.drink_weight, MAX_YIELD),
      duration: valid_duration(shot.duration),
      enjoyment: valid_enjoyment(shot.espresso_enjoyment),
      profile: clean_name(shot.profile_title),
      roaster: clean_name(shot.bean_brand),
      coffee: clean_name(shot.bean_type),
      grinder: clean_name(shot.grinder_model)
    )
  end

  def valid_weight(value, max)
    number = value.to_s[NUMBER, 1]&.tr(",", ".")&.to_f

    number if number&.positive? && number <= max
  end

  def valid_duration(value)
    value if value&.positive? && value <= MAX_DURATION
  end

  def valid_enjoyment(value)
    value if value&.between?(1, 100)
  end

  def clean_name(value)
    name = value.to_s.squish

    name unless name.empty? || IGNORED_NAMES.include?(name.downcase)
  end

  def split_countries(value)
    value.to_s.split(COUNTRY_SEPARATOR).filter_map { clean_name(it) }.uniq(&:downcase)
  end

  memo_wise def profile_groups
    build_groups(rows.filter_map { [[it.profile], it] if it.profile })
  end

  memo_wise def roaster_groups
    build_groups(rows.filter_map { [[it.roaster], it] if it.roaster })
  end

  memo_wise def coffee_groups
    build_groups(rows.filter_map { [[it.roaster, it.coffee], it] if it.coffee })
  end

  memo_wise def grinder_groups
    build_groups(rows.filter_map { [[it.grinder], it] if it.grinder })
  end

  memo_wise def origin_groups
    build_groups(rows.flat_map { |row| split_countries(row.countries).map { [[it], row] } })
  end

  def build_groups(pairs)
    groups = pairs.group_by { |parts, _| parts.map { it.to_s.downcase } }.values.map do |group|
      parts = group.map(&:first).tally.max_by(&:last).first
      Group.new(name: parts.last, roaster: (parts.first if parts.size > 1), rows: group.map(&:last))
    end

    groups.sort_by { [-it.rows.size, it.name.downcase, it.roaster.to_s.downcase] }
  end

  memo_wise def rated_rows
    rows.select(&:enjoyment)
  end

  def median(values)
    percentile(values, 50)
  end

  def percentile(values, percent)
    sorted = values.sort
    position = (sorted.size - 1) * percent / 100.0
    lower = sorted[position.floor]
    upper = sorted[position.ceil]

    lower + (upper - lower) * (position - position.floor)
  end

  def average(values)
    values.sum.to_f / values.size
  end

  def roast_date_from(string)
    typed_roast_dates[string]
  end

  memo_wise def typed_roast_dates
    Hash.new do |dates, string|
      dates[string] = (parse_date(string, user.date_format_string) if string.to_s.match?(NUMERIC_DATE))
    end
  end
end
