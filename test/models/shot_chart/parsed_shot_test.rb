require "test_helper"

class ParsedShotTest < ActiveSupport::TestCase
  test "it parses real beanconqueror correctly" do
    shot = Shot.from_file(build_stubbed(:user), File.read("test/files/beanconqueror_real.json"))
    assert_equal 1, shot.shot_data.timeframe.count
    assert shot.shot_data.data.blank?

    parsed_shot = ShotChart::ParsedShot.new(shot)
    assert_equal 488, parsed_shot.timeframe.size
    assert_equal "0.0", parsed_shot.timeframe.first
    assert_equal "34.858", parsed_shot.timeframe.last
    assert_equal %w[espresso_flow espresso_flow_weight espresso_pressure espresso_weight], parsed_shot.data.keys.sort
    assert_equal 488, parsed_shot.data["espresso_weight"].size
  end

  test "it parses long beanconqueror file with negative values correctly" do
    shot = Shot.from_file(build_stubbed(:user), File.read("test/files/beanconqueror_negative.json"))
    assert_equal 1, shot.shot_data.timeframe.count
    assert shot.shot_data.data.blank?

    parsed_shot = ShotChart::ParsedShot.new(shot)
    assert_equal 1748, parsed_shot.timeframe.size
    assert_equal "0.0", parsed_shot.timeframe.first
    assert_equal "174.244", parsed_shot.timeframe.last
    assert_equal %w[espresso_flow espresso_flow_weight espresso_weight], parsed_shot.data.keys.sort
    assert_equal 1748, parsed_shot.data["espresso_weight"].size
    assert(parsed_shot.data["espresso_flow_weight"].all? { it >= 0 })
  end

  test "it parses long beanconqueror file with missing values correctly" do
    shot = Shot.from_file(build_stubbed(:user), File.read("test/files/beanconqueror_missing_values.json"))
    assert_equal 1, shot.shot_data.timeframe.count
    assert shot.shot_data.data.blank?

    parsed_shot = ShotChart::ParsedShot.new(shot)
    assert_equal 1366, parsed_shot.timeframe.size
    assert_equal "0.0", parsed_shot.timeframe.first
    assert_equal "147.542", parsed_shot.timeframe.last
    assert_equal %w[espresso_flow espresso_flow_weight espresso_weight], parsed_shot.data.keys.sort
    assert_equal 1366, parsed_shot.data["espresso_weight"].size
    assert(parsed_shot.data["espresso_flow_weight"].all? { it >= 0 })
  end

  test "it parses correct weight from beanconqueror" do
    shot = Shot.from_file(build_stubbed(:user), File.read("test/files/beanconqueror_beverage_weight.json"))
    assert_equal 1, shot.shot_data.timeframe.count
    assert shot.shot_data.data.blank?

    parsed_shot = ShotChart::ParsedShot.new(shot)
    assert_equal 1117, parsed_shot.timeframe.size
    assert_equal "0.0", parsed_shot.timeframe.first
    assert_equal "163.198", parsed_shot.timeframe.last
    assert_equal %w[espresso_flow espresso_flow_weight espresso_weight], parsed_shot.data.keys.sort
    assert_equal 1117, parsed_shot.data["espresso_weight"].size
    assert(parsed_shot.data["espresso_flow_weight"].all? { it >= 0 })
  end

  test "it parses beanconqueror temperature file correctly" do
    shot = Shot.from_file(build_stubbed(:user), File.read("test/files/beanconqueror_temperature.json"))
    assert_equal 1, shot.shot_data.timeframe.count
    assert shot.shot_data.data.blank?

    parsed_shot = ShotChart::ParsedShot.new(shot)
    assert_equal 147, parsed_shot.timeframe.size
    assert_equal "0.0", parsed_shot.timeframe.first
    assert_equal "17.198", parsed_shot.timeframe.last
    assert_equal %w[espresso_flow espresso_flow_weight espresso_temperature_mix espresso_weight], parsed_shot.data.keys.sort
    assert_equal 147, parsed_shot.data["espresso_weight"].size
  end

  test "it parses beanconqueror water dispensed file correctly" do
    shot = Shot.from_file(build_stubbed(:user), File.read("test/files/beanconqueror_water_dispensed.json"))
    assert_equal 1, shot.shot_data.timeframe.count
    assert shot.shot_data.data.blank?

    parsed_shot = ShotChart::ParsedShot.new(shot)
    assert_equal 241, parsed_shot.timeframe.size
    assert_equal "0.0", parsed_shot.timeframe.first
    assert_equal "24.209", parsed_shot.timeframe.last
    assert_equal %w[espresso_flow espresso_pressure espresso_temperature_mix espresso_water_dispensed], parsed_shot.data.keys.sort
    assert_equal 241, parsed_shot.data["espresso_water_dispensed"].size
    assert_in_delta(3.2, parsed_shot.data["espresso_flow"][42])
    assert_in_delta(1.4, parsed_shot.data["espresso_water_dispensed"][42])
  end

  test "it prefers beanconqueror water dispensed flow over legacy water flow" do
    payload = JSON.parse(File.read("test/files/beanconqueror_water_dispensed.json"))
    payload["brewFlow"]["waterFlow"] = payload["brewFlow"]["waterDispensedFlowSecond"].map do |point|
      {"timestamp" => point["timestamp"], "brew_time" => point["brew_time"], "value" => 0}
    end

    shot = Shot.from_file(build_stubbed(:user), JSON.generate(payload))
    parsed_shot = ShotChart::ParsedShot.new(shot)

    assert_in_delta(3.2, parsed_shot.data["espresso_flow"][42])
  end

  test "it ignores beanconqueror custom metrics and axes" do
    payload = JSON.parse(File.read("test/files/beanconqueror_water_dispensed.json"))
    expected = ShotChart::ParsedShot.new(Shot.from_file(build_stubbed(:user), JSON.generate(payload)))
    payload["brewFlow"]["customMetrics"] = {"extraction" => payload["brewFlow"]["pressureFlow"].values_at(10, 100, 200).map { {"value" => 1.5, "timestamp" => it["timestamp"], "brew_time" => it["brew_time"]} }}
    payload["brewFlow"]["customAxes"] = [{"key" => "extraction", "name" => "Extraction", "unit" => "bar", "colorLight" => "#000000", "colorDark" => "#ffffff"}]

    parsed_shot = ShotChart::ParsedShot.new(Shot.from_file(build_stubbed(:user), JSON.generate(payload)))

    assert_equal expected.timeframe, parsed_shot.timeframe
    assert_equal expected.data, parsed_shot.data
  end

  test "fahrenheit? should return true only if extra enable_fahrenheit is 1" do
    {1 => true, "1" => true, 0 => false, "0" => false, nil => false}.each do |value, expected|
      shot_data = ShotData.new(data: {"espresso_weight" => [0, 1]}, timeframe: [0, 1], extra: {"enable_fahrenheit" => value}.compact)
      shot = build_stubbed(:shot, :with_shot_data, shot_data:)
      assert_equal expected, ShotChart::ParsedShot.new(shot).fahrenheit?, "enable_fahrenheit=#{value.inspect}"
    end
  end

  test "problematic stages parse without timing out" do
    payload = JSON.parse(File.read("test/files/problematic_stages.json"))
    shot_data = ShotData.new(data: payload["data"], timeframe: payload["timeframe"], brewdata: payload["brewdata"], extra: payload["extra"], profile_fields: payload["profile_fields"])
    shot = build_stubbed(:shot, duration: payload["duration"].to_f, shot_data:)

    assert_nothing_raised do
      Timeout.timeout(5) do
        ShotChart::ParsedShot.new(shot).stage_indices
      end
    end
  end

  test "alternating stage goals parse without timing out" do
    goals = Array.new(5_000) { it.even? ? 0 : 1000 }
    data = {"espresso_pressure_goal" => goals, "espresso_flow_goal" => goals, "espresso_temperature_goal" => goals}
    shot_data = ShotData.new(data:, timeframe: Array.new(5_000, &:to_s), brewdata: {}, extra: {}, profile_fields: {})
    shot = build_stubbed(:shot, duration: 0, shot_data:)

    Timeout.timeout(5) do
      assert_equal 833, ShotChart::ParsedShot.new(shot).stage_indices.size
    end
  end

  test "mix temperature goal does not affect stage detection" do
    timeframe = Array.new(10) { |index| index.to_s }
    data = {
      "espresso_pressure" => Array.new(10, 1),
      "espresso_pressure_goal" => Array.new(10, 1),
      "espresso_temperature_mix_goal" => [90, 90, 90, 90, 90, 95, 90, 95, 90, 95]
    }
    shot_data = ShotData.new(data:, timeframe:, brewdata: {}, extra: {}, profile_fields: {})
    shot = build_stubbed(:shot, duration: 10, shot_data:)

    assert_nil ShotChart::ParsedShot.new(shot).stage_indices
  end

  test "beanconqueror timestamps parse like Time.strptime" do
    shot = Shot.from_file(build_stubbed(:user), File.read("test/files/beanconqueror_negative.json"))
    parsed_shot = ShotChart::ParsedShot.new(shot)

    shot.shot_data.brewdata["brewFlow"].each_value do |samples|
      samples.each do |sample|
        assert_equal Time.strptime(sample["timestamp"], "%H:%M:%S.%L").to_f, sample["unix_timestamp"]
      end
    end
    assert_equal "0.0", parsed_shot.timeframe.first
  end

  test "beanconqueror timestamps past midnight and with other fraction lengths keep their offsets" do
    shot = Shot.from_file(build_stubbed(:user), File.read("test/files/beanconqueror_real.json"))
    samples = shot.shot_data.brewdata["brewFlow"]["weight"]
    samples.first(4).zip(%w[23:59:59.900 00:00:00.100 00:00:00.25 12:00:00.123456]).each { |sample, timestamp| sample["timestamp"] = timestamp }

    ShotChart::ParsedShot.new(shot)

    samples.first(4).each do |sample|
      assert_equal Time.strptime(sample["timestamp"], "%H:%M:%S.%L").to_f, sample["unix_timestamp"]
    end
  end

  {
    "America/New_York" => [Time.utc(2026, 3, 8, 12), %w[01:59:59.500 03:00:00.250 12:00:00.000]],
    "America/New_York fall back" => [Time.utc(2026, 11, 1, 12), %w[00:30:00.000 01:30:00.000 02:30:00.000 12:00:00.000]],
    "Australia/Lord_Howe" => [Time.utc(2026, 10, 4, 0), %w[01:59:00.000 02:30:00.000 12:00:00.000]]
  }.each do |zone, (now, timestamps)|
    test "beanconqueror timestamps on a DST day in #{zone} match Time.strptime" do
      original_zone = ENV["TZ"]
      ENV["TZ"] = zone.split.first
      shot = Shot.from_file(build_stubbed(:user), File.read("test/files/beanconqueror_real.json"))
      samples = shot.shot_data.brewdata["brewFlow"]["weight"]
      samples.zip(timestamps).each { |sample, timestamp| sample["timestamp"] = timestamp if timestamp }

      travel_to(now) do
        ShotChart::ParsedShot.new(shot)

        samples.first(timestamps.size).each do |sample|
          assert_equal Time.strptime(sample["timestamp"], "%H:%M:%S.%L").to_f, sample["unix_timestamp"], "#{zone} #{sample["timestamp"]}"
        end
      end
    ensure
      ENV["TZ"] = original_zone
    end
  end
end
