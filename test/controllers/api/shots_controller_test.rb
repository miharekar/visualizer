require "test_helper"
require "action_policy/test_helper"

module Api
  class ShotsControllerTest < ActionDispatch::IntegrationTest
    include ActionPolicy::TestHelper

    attr_reader :user, :public_user, :premium_user

    setup do
      @user = FactoryBot.create(:user)
      @public_user = FactoryBot.create(:user, :public)
      @premium_user = FactoryBot.create(:user, :premium)
    end

    test "coffee assignment rejects another owner's bag atomically" do
      premium_user.update!(coffee_management: "on")
      shot = create(:shot, user: premium_user, tag_list: "original")
      other_bag = create(:coffee_bag)

      patch api_shot_url(shot), params: {shot: {coffee_bag_id: other_bag.id, tag_list: "changed"}}, headers: auth_headers(premium_user), as: :json

      assert_response :unprocessable_content
      assert_nil shot.reload.coffee_bag_id
      assert_equal "original", shot.tag_list

      own_bag = create(:coffee_bag, roaster: create(:roaster, user: premium_user))
      patch api_shot_url(shot), params: {shot: {coffee_bag_id: own_bag.id}}, headers: auth_headers(premium_user), as: :json
      assert_response :success
      assert_equal own_bag.id, shot.reload.coffee_bag_id
    end

    test "storage timeouts return 503 for shot data but essentials remain available" do
      require "aws-sdk-s3"
      shot = create(:shot, user:, shot_data: ShotData.new)
      service = ShotData.remote_service
      service.define_singleton_method(:download) { |*| raise Seahorse::Client::NetworkingError.new(Net::ReadTimeout.new) }

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_response :service_unavailable
      assert_match "Shot storage", response.parsed_body["error"]

      get api_shot_url(shot, essentials: true), headers: auth_headers(user), as: :json
      assert_response :success

      get shot_url(shot)
      assert_response :service_unavailable
    ensure
      service.singleton_class.remove_method(:download)
    end

    test "show skips rich text queries for a shot without notes" do
      shot = create(:shot, user:)
      queries = []
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, payload| queries << payload[:name] }

      get api_shot_url(shot), headers: auth_headers(user), as: :json

      assert_response :success
      assert_not_includes queries, "ActionText::RichText Load"
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    test "index returns correct data for authenticated user" do
      FactoryBot.create_list(:shot, 5, user:, public: true)

      get api_shots_url, headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal user.id, json_response["user_id"]
      assert_equal 5, json_response["data"].length
      assert_includes json_response, "paging"
      assert_equal %w[count page limit pages], json_response["paging"].keys
      assert_equal 5, json_response["paging"]["count"]
      assert_equal 1, json_response["paging"]["page"]
      assert_equal 10, json_response["paging"]["limit"]
      assert_equal 1, json_response["paging"]["pages"]

      shot_data = json_response["data"].first
      assert_equal %w[clock id updated_at], shot_data.keys

      get api_shots_url(items: 2, page: 3), headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal user.id, json_response["user_id"]
      assert_equal 1, json_response["data"].length

      assert_equal 5, json_response["paging"]["count"]
      assert_equal 3, json_response["paging"]["page"]
      assert_equal 2, json_response["paging"]["limit"]
      assert_equal 3, json_response["paging"]["pages"]

      shot_data = json_response["data"].first
      assert_equal %w[clock id updated_at], shot_data.keys
    end

    test "index respects limit parameter" do
      FactoryBot.create_list(:shot, 5, user:, public: true)

      get api_shots_url, params: {items: 3}, headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal 3, json_response["data"].length
    end

    test "index caps limit at 100" do
      FactoryBot.create_list(:shot, 101, user:, public: true, start_time: 2.days.ago, created_at: 2.days.ago)

      get api_shots_url, params: {items: 150}, headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal 100, json_response["data"].length
    end

    test "index filters by every requested tag" do
      basket = create(:tag, name: "Basket", user: premium_user)
      high_speed = create(:tag, name: "High speed", user: premium_user)
      matching_shot = create(:shot, user: premium_user, tags: [basket, high_speed])
      create(:shot, user: premium_user, tags: [basket])

      get api_shots_url(tags: "basket,high-speed"), headers: auth_headers(premium_user), as: :json

      assert_response :success
      assert_equal [matching_shot.id], response.parsed_body["data"].pluck("id")
      assert_equal 1, response.parsed_body.dig("paging", "count")
    end

    test "index returns only public shots for unauthenticated user" do
      FactoryBot.create(:shot, user:)
      FactoryBot.create(:shot, user: public_user)

      get api_shots_url, as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_nil json_response["user_id"]
      assert_equal 1, json_response["data"].length
    end

    test "index ignores updated_after for unauthenticated user" do
      FactoryBot.create(:shot, user: public_user)

      get api_shots_url(updated_after: 1_741_500_000), as: :json

      assert_response :success

      json_response = response.parsed_body
      assert_nil json_response["user_id"]
      assert_equal 1, json_response["data"].length
    end

    test "index filters authenticated user shots by updated_after" do
      older_time = 30.minutes.ago.change(usec: 0)
      newer_time = 20.minutes.ago.change(usec: 0)
      other_time = 10.minutes.ago.change(usec: 0)
      newer_shot = nil
      travel_to older_time do
        FactoryBot.create(:shot, user:, public: true)
      end
      travel_to newer_time do
        newer_shot = FactoryBot.create(:shot, user:, public: true)
      end
      travel_to other_time do
        FactoryBot.create(:shot, user: public_user, public: true)
      end

      get api_shots_url(updated_after: 25.minutes.ago.to_i, sort: "updated_at"), headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal user.id, json_response["user_id"]
      assert_equal [newer_shot.id], json_response["data"].pluck("id")
    end

    test "index rejects non-unix updated_after values" do
      get api_shots_url(updated_after: "2026-06-07T00:00:00Z"), headers: auth_headers(user), as: :json

      assert_response :unprocessable_content
      assert_equal "updated_after must be a Unix timestamp in seconds", response.parsed_body["error"]
    end

    test "index returns non-premium shots for non-premium user" do
      FactoryBot.create_list(:shot, 5, user:, public: true)
      FactoryBot.create(:shot, user: premium_user, public: true)

      get api_shots_url, headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal 5, json_response["data"].length
    end

    test "show returns shot data" do
      shot = FactoryBot.create(:shot, user:, private_notes: "Only for me")

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal shot.id, json_response["id"]
      expected_keys = %w[
        barista bean_brand bean_notes bean_type bean_weight brewdata drink_ey drink_tds drink_weight duration
        espresso_enjoyment espresso_notes grinder_model grinder_setting id private_notes profile_title roast_date
        roast_level start_time tags updated_at user_id
      ]
      assert_equal expected_keys.sort, json_response.keys.sort
      assert_equal shot.updated_at.to_i, json_response["updated_at"]
      assert_equal "Only for me", json_response["private_notes"]
    end

    test "shot without a profile has no profile_url and profile download is rejected" do
      shot = FactoryBot.create(:shot, :with_shot_data, user:, shot_data: ShotData.new(profile_fields: Parsers::Base::PROFILE_FIELDS.index_with(nil).merge("json" => nil)))

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_response :success
      assert_not_includes response.parsed_body.keys, "profile_url"

      downloads = count_shot_data_downloads do
        get api_shot_profile_url(shot), headers: auth_headers(user)
        assert_response :unprocessable_content
        assert_equal "Shot does not have a profile", response.parsed_body["error"]

        get api_shot_profile_url(shot, format: :json), headers: auth_headers(user)
        assert_response :unprocessable_content
      end

      assert_equal 0, downloads

      shot.update!(shot_data: ShotData.new(profile_fields: {"profile_title" => "Foo", "profile_notes" => "", "advanced_shot" => "{}"}))
      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_includes response.parsed_body.keys, "profile_url"
    end

    test "profile download serves tcl for a json-only decent shot" do
      json = {"title" => "Simple", "steps" => [{"name" => "fill", "pump" => "flow", "flow" => 8, "seconds" => 20, "temperature" => 88}]}
      shot = FactoryBot.create(:shot, :with_shot_data, user:, shot_data: ShotData.new(profile_fields: Parsers::Base::PROFILE_FIELDS.index_with(nil).merge("json" => json)))

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_includes response.parsed_body.keys, "profile_url"

      get api_shot_profile_url(shot), headers: auth_headers(user)
      assert_response :success
      assert_equal "application/x-tcl", response.media_type
      assert_includes response.body, "settings_profile_type settings_2c"
      assert_includes response.body, "espresso_hold_time 15"
    end

    test "profile download serves json for a gaggimate-style shot" do
      shot = FactoryBot.create(:shot, :with_shot_data, user:, shot_data: ShotData.new(profile_fields: {"label" => "Foo"}))

      get api_shot_profile_url(shot), headers: auth_headers(user)
      assert_response :success
      assert_equal "application/json", response.media_type
    end

    test "show returns tasting assessment data when present" do
      shot = FactoryBot.create(
        :shot,
        user:,
        fragrance: 1,
        aroma: 2,
        flavor: 3,
        aftertaste: 4,
        acidity: 5,
        bitterness: 6,
        sweetness: 7,
        mouthfeel: 8
      )

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal 1, json_response["fragrance"]
      assert_equal 2, json_response["aroma"]
      assert_equal 3, json_response["flavor"]
      assert_equal 4, json_response["aftertaste"]
      assert_equal 5, json_response["acidity"]
      assert_equal 6, json_response["bitterness"]
      assert_equal 7, json_response["sweetness"]
      assert_equal 8, json_response["mouthfeel"]
    end

    test "show returns quality assessment data and score when present" do
      shot = FactoryBot.create(:shot, user:, fragrance_quality: 7, aroma_quality: 7, flavor_quality: 8, aftertaste_quality: 6, acidity_quality: 7, sweetness_quality: 8, mouthfeel_quality: 6, overall_quality: 7)

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal 7, json_response["fragrance_quality"]
      assert_equal 8, json_response["flavor_quality"]
      assert_equal 7, json_response["overall_quality"]
      assert_in_delta 89.5, json_response["quality_score"]
    end

    test "show leaves out the quality score when a quality rating is missing" do
      shot = FactoryBot.create(:shot, user:, fragrance_quality: 7, overall_quality: 7)

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal 7, json_response["fragrance_quality"]
      assert_not json_response.key?("aroma_quality")
      assert_not json_response.key?("quality_score")
    end

    test "show returns shot data in beanconqueror format" do
      shot = FactoryBot.create(:shot, user:, bean_notes: "<p><strong>Chocolate</strong></p>")

      get api_shot_url(shot), params: {format: "beanconqueror"}, headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal shot.id, json_response.dig("meta", "visualizer", "shot_id")
      expected_keys = %w[bean brew meta mill preparation]
      assert_equal expected_keys.sort, json_response.keys.sort
      assert_equal shot.updated_at.to_i, json_response.dig("meta", "visualizer", "updated_at")
      assert_equal "Chocolate", json_response.dig("meta", "visualizer", "bean_notes")
    end

    test "show returns shot data in decent format for unknown format" do
      shot = FactoryBot.create(:shot, user:, private_notes: "Only for me")

      get api_shot_url(shot), params: {format: "unknown"}, headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal shot.id, json_response["id"]
      expected_keys = %w[
        barista bean_brand bean_notes bean_type bean_weight brewdata drink_ey drink_tds drink_weight duration
        espresso_enjoyment espresso_notes grinder_model grinder_setting id private_notes profile_title roast_date
        roast_level start_time tags updated_at user_id
      ]
      assert_equal expected_keys.sort, json_response.keys.sort
      assert_equal shot.updated_at.to_i, json_response["updated_at"]
      assert_equal "Only for me", json_response["private_notes"]
    end

    test "show does not expose private notes to other users" do
      shot = FactoryBot.create(:shot, user:, private_notes: "Only for me")

      get api_shot_url(shot), headers: auth_headers(public_user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_not_includes json_response.keys, "private_notes"
    end

    test "show does not expose private notes of an orphaned shot to anonymous callers" do
      deleted_user = create(:user)
      shot = FactoryBot.create(:shot, user: deleted_user, private_notes: "Only for me")
      deleted_user.destroy!

      get api_shot_url(shot), params: {essentials: 1}, as: :json
      assert_response :success

      assert_not_includes response.parsed_body.keys, "private_notes"
    end

    test "anonymous index omits times of shots from users who hide them" do
      hidden_user = FactoryBot.create(:user, :public, hide_shot_times: true)
      hidden_shot = FactoryBot.create(:shot, user: hidden_user, public: true)
      shown_shot = FactoryBot.create(:shot, user: public_user, public: true)

      get api_shots_url, as: :json
      assert_response :success

      data = response.parsed_body["data"].index_by { it["id"] }
      assert_equal ["id"], data[hidden_shot.id].keys
      assert_equal %w[clock id updated_at], data[shown_shot.id].keys.sort
    end

    test "index with community lists public shots and your own private ones" do
      hidden_user = FactoryBot.create(:user, :public, hide_shot_times: true)
      own_private = FactoryBot.create(:shot, user:, public: false)
      own_public = FactoryBot.create(:shot, user:, public: true)
      other_public = FactoryBot.create(:shot, user: public_user, public: true)
      other_private = FactoryBot.create(:shot, user: FactoryBot.create(:user), public: false)
      hidden_shot = FactoryBot.create(:shot, user: hidden_user, public: true)

      get api_shots_url(community: 1), headers: auth_headers(user), as: :json
      assert_response :success

      data = response.parsed_body["data"].index_by { it["id"] }
      assert_equal [own_private, own_public, other_public, hidden_shot].map(&:id).sort, data.keys.sort
      assert_not_includes data.keys, other_private.id
      assert_equal ["id"], data[hidden_shot.id].keys
      assert_equal %w[clock id updated_at], data[other_public.id].keys.sort
      assert_nil response.parsed_body["paging"]["count"]
    end

    test "index with community applies the premium cap" do
      old_shot = FactoryBot.create(:shot, user: public_user, public: true, created_at: 2.months.ago)
      recent_shot = FactoryBot.create(:shot, user: public_user, public: true)

      get api_shots_url(community: 1), headers: auth_headers(user), as: :json
      assert_equal [recent_shot.id], response.parsed_body["data"].pluck("id")

      get api_shots_url(community: 1), headers: auth_headers(premium_user), as: :json
      assert_equal [old_shot.id, recent_shot.id].sort, response.parsed_body["data"].pluck("id").sort
    end

    test "index filters community shots by bean brand for a signed-in user" do
      match = FactoryBot.create(:shot, user: public_user, public: true, bean_brand: "Luma Coffee")
      FactoryBot.create(:shot, user: public_user, public: true, bean_brand: "Other Roasters")

      get api_shots_url(bean_brand: "luma", community: 1), headers: auth_headers(user), as: :json
      assert_response :success

      assert_equal [match.id], response.parsed_body["data"].pluck("id")
    end

    test "index filters public shots by canonical coffee bag" do
      canonical_bag = CanonicalCoffeeBag.create!(name: "Ethiopia Aricha", canonical_roaster: CanonicalRoaster.create!(name: "Square Mile"))
      linked = FactoryBot.create(:shot, user: public_user, public: true, canonical_coffee_bag: canonical_bag)
      FactoryBot.create(:shot, user: public_user, public: true)

      get api_shots_url(canonical_coffee_bag_id: canonical_bag.id, community: 1), headers: auth_headers(user), as: :json
      assert_equal [linked.id], response.parsed_body["data"].pluck("id")
    end

    test "index ID filters match nothing for malformed IDs" do
      deleted_user = FactoryBot.create(:user, :public)
      orphan = FactoryBot.create(:shot, user: deleted_user, public: true)
      deleted_user.destroy!
      assert_nil orphan.reload.user_id
      assert_nil orphan.canonical_coffee_bag_id

      %i[user_id canonical_coffee_bag_id].each do |filter|
        get api_shots_url(filter => "not-a-uuid", community: 1), headers: auth_headers(user), as: :json
        assert_empty response.parsed_body["data"]
      end
    end

    test "index with full returns shots without telemetry" do
      shot = FactoryBot.create(:shot, user:, bean_brand: "Luma Coffee")

      get api_shots_url(full: 1), headers: auth_headers(user), as: :json
      assert_response :success

      item = response.parsed_body["data"].first
      assert_equal shot.id, item["id"]
      assert_equal "Luma Coffee", item["bean_brand"]
      assert_not_includes item.keys, "data"
      assert_not_includes item.keys, "brewdata"
      assert_not_includes item.keys, "timeframe"
    end

    test "shot lists make no storage downloads and still link profiles" do
      shot = FactoryBot.create(:shot, :with_shot_data, user:, shot_data: ShotData.new(profile_fields: {"label" => "Foo"}))
      create(:shared_shot, shot:, user:)

      downloads = count_shot_data_downloads do
        get api_shots_url(full: 1), headers: auth_headers(user), as: :json
        assert_response :success
        assert_equal api_shot_profile_url(shot), response.parsed_body["data"].first["profile_url"]

        get shared_api_shots_url, headers: auth_headers(user), as: :json
        assert_response :success
        assert_equal api_shot_profile_url(shot), response.parsed_body.first["profile_url"]
      end

      assert_equal 0, downloads
    end

    test "shared with_data downloads each shot once" do
      2.times { create(:shared_shot, shot: FactoryBot.create(:shot, :with_shot_data, user:), user:) }

      downloads = count_shot_data_downloads do
        get shared_api_shots_url(with_data: 1), headers: auth_headers(user), as: :json
        assert_response :success
        assert_equal [[0, 1]], response.parsed_body.pluck("timeframe").uniq
      end

      assert_equal 2, downloads
    end

    test "index with full shares the account limits instead of stricter ones" do
      travel_to Time.utc(2026, 6, 1, 12, 0, 5)
      10.times do
        get api_shots_url(full: 1), headers: auth_headers(user), as: :json
        assert_response :success
      end

      get api_shots_url(full: 1), headers: auth_headers(user), as: :json
      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "10 requests per minute"

      get api_shots_url(full: 1), headers: auth_headers(premium_user), as: :json
      assert_response :success
    end

    test "show hides times from other viewers of users who hide them" do
      hidden_user = FactoryBot.create(:user, :public, hide_shot_times: true)
      shot = Shot.from_file(hidden_user, Rails.root.join("test/files/beanconqueror.json").read)
      shot.public = true
      shot.save!

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_not_includes json_response.keys, "updated_at"
      assert_not_includes json_response.to_json, "unix_timestamp"
      assert_equal "00:00:00.000", json_response["brewdata"]["brewFlow"]["weight"].first["timestamp"]
      assert_equal "00:00:00.107", json_response["brewdata"]["brewFlow"]["weight"].second["timestamp"]
      assert_equal "00:00:00.001", json_response["brewdata"]["brewFlow"]["realtimeFlow"].first["timestamp"]
      assert_includes shot.reload.shot_data.brewdata.to_json, "unix_timestamp"
      assert_equal "17:18:21.961", shot.shot_data.brewdata["brewFlow"]["weight"].first["timestamp"]

      get api_shot_url(shot), headers: auth_headers(hidden_user), as: :json
      assert_response :success
      assert_includes response.parsed_body.keys, "updated_at"
      assert_includes response.parsed_body.to_json, "unix_timestamp"
      assert_equal "17:18:21.961", response.parsed_body["brewdata"]["brewFlow"]["weight"].first["timestamp"]
    end

    test "show shifts custom metric times for other viewers of users who hide them" do
      hidden_user = FactoryBot.create(:user, :public, hide_shot_times: true)
      json = JSON.parse(Rails.root.join("test/files/beanconqueror.json").read)
      json["brewFlow"]["customMetrics"] = {"extraction" => [{"value" => 1.5, "timestamp" => "17:18:22.961", "brew_time" => "1.0"}]}
      json["brewFlow"]["customAxes"] = [{"key" => "extraction", "name" => "Extraction", "unit" => "bar", "colorLight" => "#000000", "colorDark" => "#ffffff"}]
      shot = Shot.from_file(hidden_user, json.to_json)
      shot.public = true
      shot.save!

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_response :success
      brew_flow = response.parsed_body["brewdata"]["brewFlow"]
      assert_equal "00:00:01.000", brew_flow["customMetrics"]["extraction"].first["timestamp"]
      assert_equal json["brewFlow"]["customAxes"], brew_flow["customAxes"]

      get api_shot_url(shot), headers: auth_headers(hidden_user), as: :json
      assert_response :success
      assert_equal "17:18:22.961", response.parsed_body["brewdata"]["brewFlow"]["customMetrics"]["extraction"].first["timestamp"]
    end

    test "show drops unparseable brewflow timestamps and exported time keys for other viewers" do
      hidden_user = FactoryBot.create(:user, :public, hide_shot_times: true)
      json = JSON.parse(Rails.root.join("test/files/beanconqueror.json").read)
      json["brewFlow"]["weight"][1]["timestamp"] = "bad"
      json["brewFlow"]["weight"][2]["timestamp"] = "10:00:00"
      json["meta"] = {"visualizer" => {"shot_id" => "abc", "updated_at" => 1_773_043_980, "start_time" => "2026-03-09T08:12:00.000Z"}}
      shot = Shot.from_file(hidden_user, json.to_json)
      shot.public = true
      shot.save!

      get api_shot_url(shot), headers: auth_headers(user), as: :json
      assert_response :success

      brewdata = response.parsed_body["brewdata"]
      weight = brewdata["brewFlow"]["weight"]
      assert_equal "00:00:00.000", weight.first["timestamp"]
      assert_not_includes weight.second.keys, "timestamp"
      assert_not_includes weight.third.keys, "timestamp"
      assert_equal "abc", brewdata["meta"]["visualizer"]["shot_id"]
      assert_not_includes brewdata.to_json, "updated_at"
      assert_not_includes brewdata.to_json, "start_time"
    end

    test "show returns 404 for non-existent shot" do
      get api_shot_url(id: "nonexistent"), params: {essentials: 1}, as: :json
      assert_response :not_found

      json_response = response.parsed_body
      assert_equal "Shot not found", json_response["error"]
    end

    test "shared returns all shared shots for authenticated user" do
      shot_1 = create(:shot, user:)
      shot_2 = create(:shot, user: public_user)
      create(:shared_shot, shot: shot_1, user:)
      create(:shared_shot, shot: shot_2, user:)

      get shared_api_shots_url, headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal 2, json_response.length

      shot_ids = json_response.pluck("id")
      assert_includes shot_ids, shot_1.id
      assert_includes shot_ids, shot_2.id
    end

    test "shared returns specific shot for authenticated user with valid code" do
      create(:shared_shot, user:)

      shot = create(:shot, user: public_user)
      create(:shared_shot, shot:, code: "TEST")

      get shared_api_shots_url(code: "TEST"), headers: auth_headers(user), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal shot.id, json_response["id"]
    end

    test "shared returns shot for unauthenticated user with valid code" do
      shot = create(:shot, user:)
      create(:shared_shot, shot:, code: "TEST")

      get shared_api_shots_url(code: "TEST"), as: :json
      assert_response :success

      json_response = response.parsed_body
      assert_equal shot.id, json_response["id"]
    end

    test "shared returns not found for unauthenticated user with invalid code" do
      get shared_api_shots_url(code: "INVALID"), as: :json
      assert_response :not_found

      json_response = response.parsed_body
      assert_equal "Shared shot not found", json_response["error"]
    end

    test "shared returns not found for authenticated user with invalid code" do
      create(:shared_shot, user:)

      get shared_api_shots_url(code: "INVALID"), headers: auth_headers(user), as: :json
      assert_response :not_found

      json_response = response.parsed_body
      assert_equal "Shared shot not found", json_response["error"]
    end

    test "upload accepts multipart/form-data with file parameter" do
      file_content = Rails.root.join("test/files/beanconqueror.json").read
      file = Tempfile.new(["sample_shot.json"])
      file.write(file_content)
      file.rewind

      post upload_api_shots_url, headers: auth_headers(user), params: {file: fixture_file_upload(file.path, "application/json")}

      assert_response :success
      json_response = response.parsed_body
      assert json_response["id"].present?

      # Verify the shot was created
      shot = Shot.find(json_response["id"])
      assert_equal user.id, shot.user_id
    end

    test "upload accepts multipart content type with comma separated parameters" do
      boundary = "--------1763700000"
      file_content = Rails.root.join("test/files/20210921T085910.shot").read
      body = "--#{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"file.shot\"\r\nContent-Type: application/octet-stream\r\n\r\n#{file_content}\r\n--#{boundary}--\r\n"

      post upload_api_shots_url, headers: auth_headers(user).merge("Content-Type" => "multipart/form-data, charset=utf-8, boundary=#{boundary}"), params: body

      assert_response :success
      assert_equal user.id, Shot.find(response.parsed_body["id"]).user_id
    end

    test "upload accepts JSON POST with raw body" do
      file_content = JSON.parse(Rails.root.join("test/files/beanconqueror.json").read)

      post upload_api_shots_url, headers: auth_headers(user), params: file_content, as: :json

      assert_response :success
      json_response = response.parsed_body
      assert json_response["id"].present?

      # Verify the shot was created
      shot = Shot.find(json_response["id"])
      assert_equal user.id, shot.user_id
    end

    test "index with full does not N+1 tags" do
      user.update!(premium_expires_at: 1.month.from_now)
      3.times { |i| FactoryBot.create(:shot, user:, tag_list: "tag#{i}") }
      tag_queries = []
      callback = ->(*, payload) { tag_queries << payload[:sql] if payload[:sql].include?('FROM "tags"') }

      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        get api_shots_url(full: 1), headers: auth_headers(user), as: :json
        assert_response :success
      end

      assert_equal 1, tag_queries.size
      assert_equal 3, response.parsed_body["data"].sum { it["tags"].size }
    end

    test "upload checks daily limit once for non-premium users" do
      count_queries = []
      callback = ->(*, payload) { count_queries << payload[:sql] if payload[:sql].include?('SELECT COUNT(*) FROM "shots"') }

      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        post upload_api_shots_url, headers: auth_headers(user), params: {file: fixture_file_upload(Rails.root.join("test/files/20210921T085910.shot"), "text/plain")}
        assert_response :success
      end

      assert_equal 1, count_queries.size
    end

    test "upload rejects new shots at daily limit but accepts existing shots" do
      file_content = JSON.parse(Rails.root.join("test/files/beanconqueror.json").read)
      post upload_api_shots_url, headers: auth_headers(user), params: file_content, as: :json
      assert_response :success
      create_list(:shot, Access::TIERS[:free].daily_uploads - user.shots.count, user:)
      assert_no_difference "Shot.count" do
        post upload_api_shots_url, headers: auth_headers(user), params: {file: fixture_file_upload(Rails.root.join("test/files/20210921T085910.shot"), "text/plain")}
      end
      assert_response :unprocessable_content
      assert_includes response.parsed_body["error"], "daily limit of 10 shots"

      assert_no_difference "Shot.count" do
        post upload_api_shots_url, headers: auth_headers(user), params: file_content, as: :json
      end
      assert_response :success
    end

    test "upload returns error when no file content is provided" do
      post upload_api_shots_url, headers: auth_headers(user)

      assert_response :unprocessable_content
      json_response = response.parsed_body
      assert_equal "No shot file provided. Provide a file parameter with a multipart/form-data request or a JSON body with a valid JSON object.", json_response["error"]
    end

    test "upload returns error when file content is invalid" do
      post upload_api_shots_url, headers: auth_headers(user), params: "{ invalid json content", as: :json

      assert_response :unprocessable_content
      json_response = response.parsed_body
      assert json_response["error"].present?
      assert_includes json_response["error"], "Could not save the provided file"
    end

    test "upload returns 422 for invalid JSON files" do
      post upload_api_shots_url, headers: auth_headers(user), params: {file: Rack::Test::UploadedFile.new(StringIO.new("{ invalid json"), "application/json", original_filename: "shot.json")}

      assert_response :unprocessable_content
      assert_equal "Could not save the provided file. Could not parse the file.", response.parsed_body["error"]
    end

    test "upload returns 422 for files that cannot be parsed" do
      post upload_api_shots_url, headers: auth_headers(user), params: {file: Rack::Test::UploadedFile.new(StringIO.new("clock 1\nsettings {\n"), "text/plain", original_filename: "shot.shot")}

      assert_response :unprocessable_content
      assert_equal "Could not save the provided file. Could not parse the file.", response.parsed_body["error"]
    end

    test "upload returns 422 for files with too many datapoints" do
      content = Rails.root.join("test/files/sharebrew_tsp.csv").read + "moment,1e400,1.0,,,,,,,,,sample: pressure\n"

      post upload_api_shots_url, headers: auth_headers(user), params: {file: Rack::Test::UploadedFile.new(StringIO.new(content), "text/csv", original_filename: "shot.csv")}

      assert_response :unprocessable_content
      assert_equal "Could not save the provided file. Too many datapoints", response.parsed_body["error"]
    end

    test "upload returns 422 for files over the size limit" do
      content = Rails.root.join("test/files/20210921T085910.shot").read + (" " * Parsers::Base::MAX_FILE_SIZE)

      post upload_api_shots_url, headers: auth_headers(user), params: {file: Rack::Test::UploadedFile.new(StringIO.new(content), "text/plain", original_filename: "shot.shot")}

      assert_response :unprocessable_content
      assert_includes response.parsed_body["error"], "The limit is 10 MB"
    end

    test "update returns updated shot for JSON request" do
      shot = FactoryBot.create(:shot, user:, profile_title: "Old title")

      patch api_shot_url(shot), headers: auth_headers(user), params: {shot: {profile_title: "New title"}}, as: :json

      assert_response :success
      assert_match "application/json", response.media_type

      json_response = response.parsed_body
      assert_equal "New title", json_response["profile_title"]
    end

    test "update accepts sanitized HTML notes and removes embedded media" do
      shot = FactoryBot.create(:shot, user: premium_user)
      notes = '<p><strong>Sweet</strong></p><img src="https://example.com/shot.jpg"><action-text-attachment sgid="bad"></action-text-attachment>'

      patch api_shot_url(shot), headers: auth_headers(premium_user), params: {shot: {bean_notes: notes, private_notes: notes}}, as: :json

      assert_response :success
      assert_equal "<p><strong>Sweet</strong></p>", response.parsed_body["bean_notes"]
      assert_equal "<p><strong>Sweet</strong></p>", response.parsed_body["private_notes"]
      assert_empty shot.reload.bean_notes.embeds
      assert_empty shot.private_notes.embeds
    end

    test "update authorizes with shot policy" do
      shot = FactoryBot.create(:shot, user:)

      assert_authorized_to(:update?, shot, with: ShotPolicy) do
        patch api_shot_url(shot), headers: auth_headers(user), params: {shot: {profile_title: "New title"}}, as: :json
      end
    end

    test "update rejects non-json request" do
      shot = FactoryBot.create(:shot, user:)

      patch api_shot_url(shot), headers: auth_headers(user).merge("CONTENT_TYPE" => "application/x-www-form-urlencoded"), params: {shot: {profile_title: "New title"}}

      assert_response :unprocessable_content
      json_response = response.parsed_body
      assert_equal "Request must be JSON.", json_response["error"]
    end

    test "update allows shot metadata fields for premium users" do
      premium_user = FactoryBot.create(:user, :premium, :with_shot_metadata)
      shot = FactoryBot.create(:shot, user: premium_user)

      patch api_shot_url(shot), headers: auth_headers(premium_user), params: {shot: {metadata: {"Portafilter basket" => "IMS"}}}, as: :json

      assert_response :success
      assert_equal({"Portafilter basket" => "IMS"}, shot.reload.metadata)
    end

    test "update replaces and removes tags using an array" do
      old_tag = create(:tag, name: "old", user: premium_user)
      shot = create(:shot, user: premium_user, tags: [old_tag])

      patch api_shot_url(shot), headers: auth_headers(premium_user), params: {shot: {tag_list: ["22g Decent", "High-Speed"]}}, as: :json

      assert_response :success
      assert_equal ["22g decent", "high-speed"], shot.reload.tags.order(:name).pluck(:name)

      patch api_shot_url(shot), headers: auth_headers(premium_user), params: {shot: {tag_list: []}}, as: :json

      assert_response :success
      assert_empty shot.reload.tags
    end

    test "failed update rolls back eager tags" do
      shot = create(:shot, user: premium_user, tag_list: "original")
      assert_no_difference ["Tag.count", "ShotTag.count"] do
        patch api_shot_url(shot), headers: auth_headers(premium_user), params: {shot: {tag_list: ["replacement"], acidity: 99}}, as: :json
      end
      assert_response :unprocessable_content
      assert_equal "original", shot.reload.tag_list
      assert_nil shot.acidity
    end

    test "update rejects non-owner" do
      shot = FactoryBot.create(:shot)

      patch api_shot_url(shot), headers: auth_headers(user), params: {shot: {profile_title: "New title"}}, as: :json

      assert_response :forbidden
      assert_equal "You are not authorized to perform this action.", response.parsed_body["error"]
    end

    test "destroy rejects non-owner with JSON error without JSON accept header" do
      shot = FactoryBot.create(:shot)

      delete api_shot_url(shot), headers: auth_headers(user)

      assert_response :forbidden
      assert_equal "You are not authorized to perform this action.", response.parsed_body["error"]
      assert Shot.exists?(shot.id)
    end

    test "update uploads multipart image and removes it for premium user" do
      shot = FactoryBot.create(:shot, user: premium_user)

      patch api_shot_url(shot), headers: auth_headers(premium_user).merge("HTTP_ACCEPT" => "application/json"), params: {shot: {image: fixture_file_upload(Rails.public_path.join("favicon-16x16.png"), "image/png")}}

      assert_response :success
      assert shot.reload.image.attached?
      assert response.parsed_body["image_url"].present?

      patch api_shot_url(shot), headers: auth_headers(premium_user), params: {shot: {image: nil}}, as: :json

      assert_response :success
      assert_not shot.reload.image.attached?
    end

    test "update allows tasting assessment fields for premium users" do
      premium_user = FactoryBot.create(:user, :premium)
      shot = FactoryBot.create(:shot, user: premium_user)

      patch api_shot_url(shot), headers: auth_headers(premium_user), params: {shot: {fragrance: 10, aroma: 9, flavor: 12, aftertaste: 11, acidity: 7, bitterness: 6, sweetness: 8, mouthfeel: 13}}, as: :json

      assert_response :success
      shot.reload
      assert_equal 10, shot.fragrance
      assert_equal 9, shot.aroma
      assert_equal 12, shot.flavor
      assert_equal 11, shot.aftertaste
      assert_equal 7, shot.acidity
      assert_equal 6, shot.bitterness
      assert_equal 8, shot.sweetness
      assert_equal 13, shot.mouthfeel
    end

    test "update allows quality assessment fields for premium users" do
      premium_user = FactoryBot.create(:user, :premium)
      shot = FactoryBot.create(:shot, user: premium_user, aroma_quality: 4)

      patch api_shot_url(shot), headers: auth_headers(premium_user), params: {shot: {fragrance_quality: 9, aroma_quality: 0, overall_quality: 5}}, as: :json

      assert_response :success
      shot.reload
      assert_equal 9, shot.fragrance_quality
      assert_nil shot.aroma_quality
      assert_equal 5, shot.overall_quality
    end

    test "update rejects quality ratings outside the 9-point scale" do
      premium_user = FactoryBot.create(:user, :premium)
      shot = FactoryBot.create(:shot, user: premium_user)

      patch api_shot_url(shot), headers: auth_headers(premium_user), params: {shot: {overall_quality: 10}}, as: :json

      assert_response :unprocessable_content
      assert_nil shot.reload.overall_quality
    end

    test "update rejects quality assessment fields for non-premium users" do
      shot = FactoryBot.create(:shot, user:)

      patch api_shot_url(shot), headers: auth_headers(user), params: {shot: {overall_quality: 7}}, as: :json

      assert_response :bad_request
      assert_nil shot.reload.overall_quality
    end

    test "update rejects shot metadata fields for non-premium users" do
      shot = FactoryBot.create(:shot, user:)

      patch api_shot_url(shot), headers: auth_headers(user), params: {shot: {metadata: {"Portafilter basket" => "IMS"}}}, as: :json

      assert_response :bad_request
      assert_equal "param is missing or the value is empty or invalid: shot", response.parsed_body["error"]
      assert_empty shot.reload.metadata
    end

    test "update rejects tasting assessment fields for non-premium users" do
      shot = FactoryBot.create(:shot, user:)

      patch api_shot_url(shot), headers: auth_headers(user), params: {shot: {fragrance: 10}}, as: :json

      assert_response :bad_request
      assert_equal "param is missing or the value is empty or invalid: shot", response.parsed_body["error"]
      assert_nil shot.reload.fragrance
    end

    test "update rejects tag removal for non-premium users with a JSON error" do
      shot = FactoryBot.create(:shot, user:)

      patch api_shot_url(shot), headers: auth_headers(user), params: {shot: {tag_list: []}}, as: :json

      assert_response :bad_request
      assert_equal "param is missing or the value is empty or invalid: shot", response.parsed_body["error"]
    end

    test "basic auth does not create a persisted session or set a session cookie" do
      FactoryBot.create(:shot, user:, public: true)

      assert_no_difference "Session.count" do
        get api_shots_url, headers: auth_headers(user), as: :json
      end

      assert_response :success
      assert_not_includes response.headers["Set-Cookie"].to_s, "session_id="
    end

    test "bearer auth does not create a persisted session or set a session cookie" do
      token = create_access_token_for(user)
      FactoryBot.create(:shot, user:, public: true)

      assert_no_difference "Session.count" do
        get api_shots_url, headers: bearer_headers(token), as: :json
      end

      assert_response :success
      assert_not_includes response.headers["Set-Cookie"].to_s, "session_id="
    end

    test "stored token hashes are not accepted as bearer tokens" do
      token = create_access_token_for(user)

      get api_me_url, headers: bearer_headers(token), as: :json
      assert_response :success

      get api_me_url, headers: {"Authorization" => "Bearer #{token.token}"}, as: :json
      assert_response :unauthorized
    end

    test "access tokens are only accepted in the authorization header" do
      token = create_access_token_for(user)

      get api_me_url(access_token: token.plaintext_token), as: :json
      assert_response :unauthorized

      get api_me_url, params: {bearer_token: token.plaintext_token}, as: :json
      assert_response :unauthorized

      get api_me_url, headers: bearer_headers(token), as: :json
      assert_response :success
    end

    test "tokens without read scope only see what anonymous requests see" do
      token = create_access_token_for(user, scopes: "upload write")
      shot = FactoryBot.create(:shot, user:, private_notes: "Only for me")
      public_shot = FactoryBot.create(:shot, user: public_user, public: true)

      get api_shots_url, headers: bearer_headers(token), as: :json
      assert_response :success
      assert_equal [public_shot.id], response.parsed_body["data"].pluck("id")

      get api_shot_url(shot), params: {essentials: 1}, headers: bearer_headers(token), as: :json
      assert_response :success
      assert_not_includes response.parsed_body.keys, "private_notes"

      get shared_api_shots_url, headers: bearer_headers(token), as: :json
      assert_response :not_found
    end

    private

    def auth_headers(user)
      {"HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(user.email, "password")}
    end

    def bearer_headers(token)
      {"Authorization" => "Bearer #{token.plaintext_token}"}
    end

    def create_access_token_for(user, scopes: "read write upload")
      application = Doorkeeper::Application.create!(name: "Test App", owner: user, redirect_uri: "urn:ietf:wg:oauth:2.0:oob")
      Doorkeeper::AccessToken.create!(application:, resource_owner_id: user.id, scopes:, expires_in: 1.week)
    end
  end
end
