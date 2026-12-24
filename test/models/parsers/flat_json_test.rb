require "test_helper"

module Parsers
  class FlatJsonTest < ActiveSupport::TestCase
    setup do
      @payload = {
        timestamp: 1798000000,
        elapsed: [0.1, 0.4, 0.7],
        pressure: [1.5, 6.0, 9.0],
        flow: [0.0, 2.5, 2.0],
        weight: [0.0, 1.2, 3.4],
        pressure_goal: [0.0, 9.0, 9.0],
        flow_goal: [0.0, 0.0, 0.0],
        temperature_basket: [93.8, 93.5, 93.1],
        temperature_mix: [93.7, 93.4, 93.0],
        temperature_goal: [93.0, 93.0, 93.0],
        profile_title: "Test profile",
        bean_weight: "18.5",
        drink_weight: "36.4",
        bean_brand: "Test roaster",
        bean_type: "Test bean",
        grinder_model: "Test grinder",
        grinder_setting: "10",
        espresso_enjoyment: 70,
        espresso_notes: "Test notes",
        barista: "Test barista"
      }
    end

    test "extracts telemetry and metadata" do
      shot = Shot.from_file(build_stubbed(:user), JSON.generate(@payload))

      assert shot.valid?
      assert_equal "Parsers::FlatJson", shot.shot_data.brewdata["parser"]
      assert_equal Time.at(1798000000).utc, shot.start_time
      assert_equal "Test profile", shot.profile_title
      assert_in_delta 0.7, shot.duration
      assert_equal @payload[:elapsed], shot.shot_data.timeframe
      FlatJson::DATA_LABELS.each { |label| assert_equal @payload[label.to_sym], shot.shot_data.data["espresso_#{label}"] }
      assert_equal "18.5", shot.bean_weight
      assert_equal "36.4", shot.drink_weight
      assert_equal "Test roaster", shot.bean_brand
      assert_equal "Test bean", shot.bean_type
      assert_equal "Test grinder", shot.grinder_model
      assert_equal "10", shot.grinder_setting
      assert_equal 70, shot.espresso_enjoyment
      assert_equal "Test notes", shot.espresso_notes.to_plain_text
      assert_equal "Test barista", shot.barista
    end

    test "accepts files with only elapsed and pressure" do
      shot = Shot.from_file(build_stubbed(:user), JSON.generate(@payload.slice(:timestamp, :elapsed, :pressure, :profile_title)))

      assert shot.valid?
      assert_equal ["espresso_pressure"], shot.shot_data.data.keys
      assert_in_delta 0.7, shot.duration
    end
  end
end
