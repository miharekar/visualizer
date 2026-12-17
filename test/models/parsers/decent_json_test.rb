require "test_helper"

module Parsers
  class DecentJsonTest < ActiveSupport::TestCase
    setup do
      @user = build_stubbed(:user)
    end

    def new_shot(path, user: @user)
      Shot.from_file(user, File.read(path))
    end
    test "extracts fields from .json upload file and replaces content when .shot of same shot" do
      @user = create(:user, :public)

      path = "test/files/20211019T100744"
      shot = new_shot("#{path}.json")
      assert_equal @user, shot.user
      assert shot.public
      assert_equal "Easy blooming - active pressure decline", shot.profile_title
      assert_equal "2021-10-19 08:07:44", shot.start_time.to_fs(:db)
      assert_equal "Parsers::DecentJson", shot.shot_data.brewdata["parser"]
      assert_equal 109, shot.shot_data.timeframe.size
      assert_equal "0.044", shot.shot_data.timeframe.first
      assert_equal "26.999", shot.shot_data.timeframe.last
      assert_in_delta(26.999, shot.duration)
      assert_equal Parsers::DecentTcl::DATA_LABELS.sort, shot.shot_data.data.keys.sort
      assert_equal 110, shot.shot_data.data["espresso_pressure"].size
      assert_equal 19, shot.shot_data.extra.keys.size
      assert_equal 46, shot.shot_data.profile_fields.keys.size
      assert_equal "42.6", shot.drink_weight
      assert_equal "EK43 with SSP HU", shot.grinder_model
      assert_equal "2.4", shot.grinder_setting
      assert_equal "BeBerry", shot.bean_brand
      assert_equal "Shantawene", shot.bean_type
      assert_nil shot.roast_level
      assert_equal "05.10.2021", shot.roast_date
      assert_equal "0", shot.drink_tds
      assert_equal "0", shot.drink_ey
      assert_equal 0, shot.espresso_enjoyment
      assert_nil shot.espresso_notes.body
      assert_equal "With BPlus", shot.bean_notes.to_plain_text
      assert_equal "Miha Rekar", shot.shot_data.extra["my_name"]
      assert_equal "Miha Rekar", shot.barista
      assert_equal "MimojaCafe", shot.shot_data.extra["skin"]
      assert_equal "4567", shot.shot_data.extra["sn"]
      assert_equal File.read("#{path}.tcl"), shot.shot_data.tcl_profile
      assert_equal File.read("#{path}.json_profile"), shot.shot_data.json_profile
      assert_equal File.read("#{path}.csv"), shot.shot_data.csv_profile

      shot.save!
      old_id = shot.id
      shot = new_shot("#{path}.shot")
      shot.save!
      assert_equal old_id, shot.id

      assert_equal @user, shot.user
      assert_equal "Easy blooming - active pressure decline", shot.profile_title
      assert_equal "2021-10-19 08:07:44", shot.start_time.to_fs(:db)
      assert_equal "Parsers::DecentTcl", shot.shot_data.brewdata["parser"]
      assert_equal 109, shot.shot_data.timeframe.size
      assert_equal "0.044", shot.shot_data.timeframe.first
      assert_equal "26.999", shot.shot_data.timeframe.last
      assert_in_delta(26.999, shot.duration)
      assert_equal Parsers::DecentTcl::DATA_LABELS.sort, shot.shot_data.data.keys.sort
      assert_equal 110, shot.shot_data.data["espresso_pressure"].size
      assert_equal 16, shot.shot_data.extra.keys.size
      assert_equal 46, shot.shot_data.profile_fields.keys.size
      assert_equal "42.6", shot.drink_weight
      assert_equal "EK43 with SSP HU", shot.grinder_model
      assert_equal "2.4", shot.grinder_setting
      assert_equal "BeBerry", shot.bean_brand
      assert_equal "Shantawene", shot.bean_type
      assert_nil shot.roast_level
      assert_equal "05.10.2021", shot.roast_date
      assert_equal "0", shot.drink_tds
      assert_equal "0", shot.drink_ey
      assert_equal 80, shot.espresso_enjoyment
      assert_nil shot.espresso_notes.body
      assert_equal "With BPlus", shot.bean_notes.to_plain_text
      assert_equal "Miha Rekar", shot.shot_data.extra["my_name"]
      assert_equal "Miha Rekar", shot.barista
      assert_equal "MimojaCafe", shot.shot_data.extra["skin"]
      assert_equal File.read("#{path}.tcl"), shot.shot_data.tcl_profile
      assert_equal File.read("#{path}.json_profile"), shot.shot_data.json_profile
    end

    test "handles invalid profile string" do
      shot = new_shot("test/files/invalid_profile.json")
      assert shot.valid?
      assert_equal "phaad/Extractamundo Dos!", shot.profile_title
      assert_equal 101, shot.shot_data.timeframe.size
    end

    test "extracts separate basket and mix temperature goals" do
      payload = JSON.parse(File.read("test/files/20211019T100744.json"))
      basket_goal = payload.dig("temperature", "goal")
      mix_goal = basket_goal.map { |value| value.to_f + 2 }
      payload["temperature"]["mix_goal"] = mix_goal

      shot = Shot.from_file(@user, JSON.generate(payload))

      assert_equal basket_goal, shot.shot_data.data["espresso_temperature_goal"]
      assert_equal mix_goal, shot.shot_data.data["espresso_temperature_mix_goal"]
    end

    test "does not add an empty mix temperature goal to legacy uploads" do
      shot = new_shot("test/files/20211019T100744.json")

      assert_not shot.shot_data.data.key?("espresso_temperature_mix_goal")
    end

    test "rejects malformed JSON containing invalid UTF-8 bytes" do
      error = assert_raises(Parsers::Base::InvalidFile) { Shot.from_file(@user, "{\"a\": \"\xff\x01\"".b) }
      assert_equal "Could not parse the file.", error.message
    end

    test "rejects GaggiMate and Meticulous profile files" do
      %w[gaggimate-v1.json meticulous.shot.json].each do |fixture|
        profile = JSON.parse(File.read("test/files/#{fixture}"))["profile"]
        error = assert_raises(Parsers::Base::InvalidFile) { Shot.from_file(@user, JSON.generate(profile)) }
        assert_equal "This is a profile file, not a shot file.", error.message
      end
    end

    test "stores files that crash the parser" do
      file = JSON.generate(temperature: 93, id: SecureRandom.uuid)

      error = assert_raises(Parsers::Base::InvalidFile) { Shot.from_file(@user, file) }

      assert_equal "Could not parse the file.", error.message
      assert(Dir["#{ActiveStorage::Blob.service.root}/**/debug/*"].any? { File.read(it) == file })
    end

    test "rejects an unsupported JSON shape" do
      payload = {
        author: "Pullograph",
        data: {espresso_weight: [1.0, 2.0]},
        metadata: {duration: 1.0},
        profile_title: "Pullograph",
        timeframe: [0.5, 1.0]
      }

      shot = Shot.from_file(@user, JSON.generate(payload))

      assert_not shot.valid?
      assert_includes shot.errors[:sha], "can't be blank"
    end

    test "handles even more invalid profile string" do
      shot = new_shot("test/files/invalid_profile_2.json")
      assert shot.valid?
      assert_equal "fill brew release", shot.profile_title
      assert_equal 237, shot.shot_data.timeframe.size
    end

    test "handles even more even more invalid profile string" do
      shot = new_shot("test/files/invalid_profile_3.json")
      assert shot.valid?
      assert_equal "Flow profile for milky drinks", shot.profile_title
      assert_equal 105, shot.shot_data.timeframe.size
    end

    test "keeps telemetry when app metadata is text" do
      payload = JSON.parse(File.read("test/files/20211019T100744.json"))
      ["DE1", {"data" => "unknown"}, {"data" => {"settings" => "unknown"}}].each do |app|
        shot = Shot.from_file(@user, JSON.generate(payload.merge("app" => app)))

        assert_equal payload["elapsed"], shot.shot_data.timeframe
        assert_nil shot.bean_brand
      end
    end

    test "handles invalid settings" do
      shot = new_shot("test/files/invalid_settings.json")
      assert shot.valid?
      assert_equal "HELLCAFE Synesso mvp", shot.profile_title
      assert_equal 145, shot.shot_data.timeframe.size
    end

    test "handles very invalid settings" do
      shot = new_shot("test/files/very_invalid_settings.json")
      assert shot.valid?
      assert_equal "Visualizer/Filter 2.0.2 15 in 18 1:4-5", shot.profile_title
      assert_equal 679, shot.shot_data.timeframe.size
    end

    test "handles invalid file" do
      shot = new_shot("test/files/invalid_file.something")
      assert_not shot.valid?
    end

    test "handles pyde1 fake tcl file" do
      shot = new_shot("test/files/pyde.faketcl")
      assert shot.valid?
      assert_equal "Extractamundo Dos!", shot.profile_title
      assert_equal 98, shot.shot_data.timeframe.size
    end

    test "handles empty instructions inside advanced_shot" do
      shot = new_shot("test/files/empty_flow.shot")
      assert shot.valid?
      assert_equal "6BarFlat", shot.profile_title
      assert_equal 80, shot.shot_data.timeframe.size
    end

    test "extracts newlines in bean notes from .shot file" do
      shot = new_shot("test/files/20240202T063530.shot")
      assert shot.valid?
      assert_equal %w[chocolate woodsy smooth], Nokogiri::HTML5.fragment(shot.rich_text_html(:bean_notes)).css("li").map(&:text)
    end
  end
end
