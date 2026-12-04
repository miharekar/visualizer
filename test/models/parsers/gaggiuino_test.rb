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
      assert_equal "Parsers::Gaggiuino", shot.information.brewdata["parser"]
      assert_equal "Zer0", shot.profile_title
      assert_equal "2024-10-09 06:39:30", shot.start_time.to_fs(:db)
      assert_equal 279, shot.information.timeframe.size
      assert_in_delta(0.2, shot.information.timeframe.first)
      assert_in_delta(42.2, shot.information.timeframe.last)
      assert_in_delta(42.2, shot.duration)
      assert_equal Parsers::Gaggiuino::DATA_LABELS_MAP.values.sort, shot.information.data.keys.sort
      assert_equal 279, shot.information.data["espresso_pressure"].size
      assert_in_delta(0.74, shot.information.data["espresso_water_dispensed"][42])
    end

    test "detects gaggiuino stage indices" do
      shot = new_shot("test/files/gaggiuino-1020.json")
      chart = ShotChart.new(with_shot_data(shot))

      assert_equal [98, 164], chart.parsed_shot.stage_indices
      assert_equal [{value: 15000.0}, {value: 25000.0}], chart.stages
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
