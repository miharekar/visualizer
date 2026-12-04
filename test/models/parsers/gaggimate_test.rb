require "test_helper"

module Parsers
  class GaggimateTest < ActiveSupport::TestCase
    setup do
      @user = build_stubbed(:user)
    end

    def new_shot(path, user: @user)
      Shot.from_file(user, File.read(path))
    end

    test "extracts gaggimate v1 shot file" do
      shot = new_shot("test/files/gaggimate-v1.json")
      assert shot.valid?
      assert_equal "Parsers::Gaggimate", shot.shot_data.brewdata["parser"]
      assert_equal "Blooming Espresso", shot.profile_title
      assert_equal "2025-07-18 11:41:51", shot.start_time.to_fs(:db)
      assert_equal 213, shot.shot_data.timeframe.size
      assert_in_delta(0.88, shot.shot_data.timeframe.first)
      assert_in_delta(22.823, shot.shot_data.timeframe.last)
      assert_in_delta(22.823, shot.duration)
      expected_keys = Parsers::Gaggimate::DATA_LABELS_MAP.values + Parsers::Gaggimate::EXTRA_LABELS
      assert_equal expected_keys.sort, shot.shot_data.data.keys.sort
      assert_equal 213, shot.shot_data.data["espresso_pressure"].size
      assert_in_delta(9.916, shot.shot_data.data["espresso_flow"][2])
      assert_in_delta(9.916, shot.shot_data.data["espresso_flow_weight"][2])
      assert_equal "81.73", shot.drink_weight
    end

    test "extracts gaggimate v0 shot file" do
      shot = new_shot("test/files/gaggimate-v0.json")
      assert shot.valid?
      assert_equal "Parsers::Gaggimate", shot.shot_data.brewdata["parser"]
      assert_equal "Default", shot.profile_title
      assert_equal "2025-07-26 14:08:25", shot.start_time.to_fs(:db)
      assert_operator shot.shot_data.timeframe.size, :>, 0
      assert_in_delta(0.866, shot.shot_data.timeframe.first)
      expected_keys = Parsers::Gaggimate::DATA_LABELS_MAP.values + Parsers::Gaggimate::EXTRA_LABELS
      assert_equal expected_keys.sort, shot.shot_data.data.keys.sort
      assert_equal shot.shot_data.timeframe.size, shot.shot_data.data["espresso_pressure"].size
      assert_equal "238.54", shot.drink_weight
      assert_in_delta(10.146, shot.shot_data.data["espresso_flow_weight"][0])
    end

    test "parses missing timestamp as current time" do
      travel_to Time.zone.parse("2026-02-24 10:00:00 UTC") do
        payload = JSON.parse(File.read("test/files/gaggimate-v1.json")).except("timestamp")
        shot = Shot.from_file(@user, payload.to_json)

        assert shot.valid?
        assert_equal Time.utc(2026, 2, 24, 10, 0, 0), shot.start_time
      end
    end

    test "validates v1 data consistency" do
      shot = new_shot("test/files/gaggimate-v1.json")

      shot.shot_data.data.each do |key, values|
        assert_equal shot.shot_data.timeframe.size, values.size, "#{key} array size mismatch"
      end
    end

    test "validates v0 data consistency" do
      shot = new_shot("test/files/gaggimate-v0.json")

      shot.shot_data.data.each do |key, values|
        assert_equal shot.shot_data.timeframe.size, values.size, "#{key} array size mismatch"
      end
    end

    test "validate using v for flow weight" do
      shot = new_shot("test/files/gaggimate2.json")
      assert_in_delta(0, shot.shot_data.data["espresso_flow_weight"][0])
      assert_in_delta(0.833, shot.shot_data.data["espresso_flow_weight"][40])
      assert_equal "36.79", shot.drink_weight
    end

    test "uses vf when measured flow stays below one gram per second" do
      shot = new_shot("test/files/gaggimate-vf-under-one.json")

      assert_in_delta(0.1, shot.shot_data.data["espresso_flow_weight"][6])
      assert_in_delta(0.03, shot.shot_data.data["espresso_flow_weight"][10])
      assert_equal "0.3", shot.drink_weight
    end

    test "detects gaggimate stage indices" do
      shot = new_shot("test/files/gaggimate-v1.json")
      chart = ShotChart.new(shot)

      assert_equal [72], chart.parsed_shot.stage_indices
      assert_equal [{value: 8327.0}], chart.stages
    end
  end
end
