require "test_helper"

module Parsers
  class GaggiuinoTest < ActiveSupport::TestCase
    setup do
      @user = build_stubbed(:user)
    end

    def new_shot(path, user: @user)
      Shot.from_file(user, File.read(path))
    end

    test "extracts gaggiuino shot file" do
      shot = new_shot("test/files/gaggiuino-1020.json")
      assert shot.valid?
      assert_equal "Parsers::Gaggiuino", shot.shot_data.brewdata["parser"]
      assert_equal "Zer0", shot.profile_title
      assert_equal "2024-10-09 06:39:30", shot.start_time.to_fs(:db)
      assert_equal 279, shot.shot_data.timeframe.size
      assert_in_delta(0.2, shot.shot_data.timeframe.first)
      assert_in_delta(42.2, shot.shot_data.timeframe.last)
      assert_in_delta(42.2, shot.duration)
      assert_equal Parsers::Gaggiuino::DATA_LABELS_MAP.values.sort, shot.shot_data.data.keys.sort
      assert_equal 279, shot.shot_data.data["espresso_pressure"].size
      assert_in_delta(0.74, shot.shot_data.data["espresso_water_dispensed"][42])
    end

    test "detects gaggiuino stage indices" do
      shot = new_shot("test/files/gaggiuino-1020.json")
      chart = ShotChart.new(shot)

      assert_equal [98, 164], chart.parsed_shot.stage_indices
      assert_equal [{value: 15000.0}, {value: 25000.0}], chart.stages
    end

    test "extracts gaggiuino rest api shot with columnar datapoints" do
      payload = JSON.parse(File.read("test/files/gaggiuino-1020.json"))
      rows = payload["datapoints"]
      payload["datapoints"] = rows.first.keys.index_with do |key|
        rows.map { |point| key == "waterPumped" ? point[key].round : (point[key] * (key == "timeInShot" ? 0.01 : 10)).round }
      end
      shot = Shot.from_file(@user, payload.to_json)

      assert shot.valid?
      assert_equal "Zer0", shot.profile_title
      assert_equal 279, shot.shot_data.timeframe.size
      assert_in_delta(0.2, shot.shot_data.timeframe.first)
      assert_in_delta(42.2, shot.shot_data.timeframe.last)
      assert_equal 279, shot.shot_data.data["espresso_pressure"].size
      assert_in_delta(0.3, shot.shot_data.data["espresso_pressure"].first)
      assert_in_delta(0.7, shot.shot_data.data["espresso_water_dispensed"][42])
      assert_in_delta(rows.last["shotWeight"], shot.drink_weight.to_f, 0.1)
    end

    test "parses short timestamp as current time" do
      travel_to Time.zone.parse("2026-02-24 10:00:00 UTC") do
        payload = JSON.parse(File.read("test/files/gaggiuino-1020.json"))
        payload["timestamp"] = ""
        shot = Shot.from_file(@user, payload.to_json)

        assert_equal Time.utc(2026, 2, 24, 10, 0, 0), shot.start_time
      end
    end
  end
end
