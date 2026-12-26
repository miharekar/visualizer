require "test_helper"

module Api
  class AccessTest < ActionDispatch::IntegrationTest
    setup do
      travel_to Time.utc(2026, 6, 1, 12, 0, 5)
      @free = create(:user)
      @premium = create(:user, :premium)
      @owner = create(:user, :public, :premium)
    end

    test "anonymous requests are limited to 5 per minute per IP with retry info and an upgrade link" do
      5.times do
        get api_canonical_roasters_url, as: :json
        assert_response :success
      end

      get api_canonical_roasters_url, as: :json

      assert_response :too_many_requests
      body = response.parsed_body
      assert_includes body["error"], "5 requests per minute"
      assert_equal premium_index_url, body["upgrade_url"]
      assert_equal body["retry_after"].to_s, response.headers["Retry-After"]
      assert body["retry_after"].between?(1, 60)

      get api_canonical_roasters_url, as: :json, env: {"REMOTE_ADDR" => "9.9.9.9"}
      assert_response :success
    end

    test "free accounts get 10 per minute and 50 per 10 minutes by user, not by IP" do
      10.times do
        get api_me_url, headers: basic(@free), as: :json
        assert_response :success
      end
      get api_me_url, headers: basic(@free), as: :json
      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "10 requests per minute"

      other = create(:user)
      get api_me_url, headers: basic(other), as: :json
      assert_response :success
    end

    test "premium accounts get 100 per minute without an upgrade link" do
      100.times do
        get api_me_url, headers: basic(@premium), as: :json
        assert_response :success
      end

      get api_me_url, headers: basic(@premium), as: :json

      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "100 requests per minute"
      assert_not response.parsed_body.key?("upgrade_url")
    end

    test "retry after reports the longest exhausted window and clears every one" do
      Rails.cache.write("access/api/minute/ip/127.0.0.1/#{Access.bucket(1.minute).first}", 5, expires_in: 1.minute)
      Rails.cache.write("access/api/10 minutes/ip/127.0.0.1/#{Access.bucket(10.minutes).first}", 20, expires_in: 10.minutes)

      get api_canonical_roasters_url
      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "20 requests per 10 minutes"
      assert_equal "595", response.headers["Retry-After"]

      travel 595.seconds
      get api_canonical_roasters_url
      assert_response :success
    end

    test "me tells whether the account is premium" do
      get api_me_url, headers: basic(@free), as: :json
      assert_equal false, response.parsed_body["premium"]

      get api_me_url, headers: basic(@premium), as: :json
      assert_equal true, response.parsed_body["premium"]
    end

    test "rate limit headers report daily reads for free accounts and 10 minutes for writes and premium" do
      2.times { get api_me_url, headers: basic(@free), as: :json }
      assert_rate_limit_headers 200, 198, Time.utc(2026, 6, 2)

      post upload_api_shots_url, headers: basic(@free)
      assert_rate_limit_headers 50, 47, Time.utc(2026, 6, 1, 12, 10)

      get api_me_url, headers: basic(@premium), as: :json
      assert_rate_limit_headers 500, 499, Time.utc(2026, 6, 1, 12, 10)
    end

    test "rate limit headers report the limit that rejected the request" do
      6.times { get api_canonical_roasters_url, headers: {"Origin" => "https://example.com"} }

      assert_response :too_many_requests
      assert_rate_limit_headers 5, 0, Time.utc(2026, 6, 1, 12, 1)
      assert_includes response.headers["Access-Control-Expose-Headers"], "X-RateLimit-Remaining"
    end

    test "daily reads are capped for free accounts but uploads are not counted" do
      Rails.cache.write("access/api/day/user/#{@free.id}/#{Access.bucket(1.day).first}", 199, expires_in: 1.day)

      get api_me_url, headers: basic(@free), as: :json
      assert_response :success
      get api_me_url, headers: basic(@free), as: :json
      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "200 requests per day"

      Rails.cache.delete("access/api/minute/user/#{@free.id}/#{Access.bucket(1.minute).first}")
      post upload_api_shots_url, params: {file: fixture_file_upload(Rails.root.join("test/files/20210921T085910.shot"), "text/plain")}, headers: basic(@free)
      assert_response :success
    end

    test "HEAD consumes daily reads and short window rejections do not" do
      (12..19).each do |hour|
        travel_to Time.utc(2026, 6, 1, hour, 0, 5)
        5.times do
          head api_canonical_roasters_url
          assert_response :success
        end
      end

      travel_to Time.utc(2026, 6, 1, 20, 0, 5)
      5.times do
        head api_canonical_roasters_url
        assert_response :success
      end
      10.times do
        head api_canonical_roasters_url
        assert_response :too_many_requests
      end

      travel_to Time.utc(2026, 6, 1, 21, 0, 5)
      5.times do
        head api_canonical_roasters_url
        assert_response :success
      end

      travel 1.minute
      get api_canonical_roasters_url, as: :json
      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "50 requests per day"
      assert_equal (Time.utc(2026, 6, 2) - Time.current).to_i.to_s, response.headers["Retry-After"]

      travel_to Time.utc(2026, 6, 2, 0, 0, 5)
      head api_canonical_roasters_url
      assert_response :success
    end

    test "premium has no daily read cap" do
      Rails.cache.write("access/api/day/user/#{@premium.id}/#{Access.bucket(1.day).first}", 100_000, expires_in: 1.day)

      get api_me_url, headers: basic(@premium), as: :json

      assert_response :success
    end

    test "write-only OAuth token shares the anonymous quota when ignored on shot reads" do
      auth = bearer(@premium, "write")

      4.times do
        get api_shots_url(items: 99), headers: auth
        assert_response :success
        assert_equal 10, response.parsed_body.dig("paging", "limit")
      end
      get api_shots_url
      assert_response :success
      get api_shots_url, headers: auth
      assert_response :too_many_requests
    end

    %i[api_canonical_roasters_url api_canonical_coffee_bags_url].each do |endpoint|
      test "#{endpoint} uses anonymous page size for OAuth without read scope" do
        get public_send(endpoint, items: 99), headers: bearer(@premium, "write")
        assert_response :success
        assert_equal 10, response.parsed_body.dig("paging", "limit")

        get public_send(endpoint, items: 99), headers: bearer(@premium, "read")
        assert_response :success
        assert_equal 99, response.parsed_body.dig("paging", "limit")
      end
    end

    test "write-only OAuth token shares the anonymous quota across canonical searches" do
      auth = bearer(@premium, "write")
      5.times do
        get api_canonical_roasters_url, headers: auth
        assert_response :success
      end
      get api_canonical_coffee_bags_url, headers: auth
      assert_response :too_many_requests
    end

    test "canonical searches still reject restricted accounts and mandatory reads still require scope" do
      %i[disabled unconfirmed].each do |status|
        get api_canonical_roasters_url, headers: bearer(create(:user, status), "write")
        assert_response :forbidden
      end

      get api_me_url, headers: bearer(@premium, "write")
      assert_response :forbidden
    end

    test "disabled and unconfirmed accounts are rejected and still consume their quotas" do
      %i[disabled unconfirmed].each do |status|
        user = create(:user, status)
        10.times do
          get api_me_url, headers: basic(user)
          assert_response :forbidden
        end
        get api_me_url, headers: basic(user)
        assert_response :too_many_requests
      end
    end

    test "failed basic auth attempts throttle that account on the same IP, not unrelated valid credentials" do
      2.times do
        5.times do
          get api_me_url, headers: basic(@free, "wrong")
          assert_response :unauthorized
        end
        travel 1.minute
      end

      get api_me_url, headers: basic(@free)
      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "sign-in attempts"
      assert_not response.parsed_body.key?("upgrade_url")

      get api_me_url, headers: basic(@premium), as: :json
      assert_response :success

      travel 10.minutes
      get api_me_url, headers: basic(@free)
      assert_response :success
    end

    test "an IP with no Basic auth failures can authenticate more than 50 uncached clients" do
      51.times do
        get api_me_url, headers: basic(create(:user, :premium))
        assert_response :success
      end
    end

    test "rotating basic auth usernames share an IP ceiling of 50 failures" do
      get api_me_url, headers: basic(@premium)
      assert_response :success
      49.times do |index|
        get api_me_url, headers: unknown_basic(index)
      end
      travel 1.minute
      get api_me_url, headers: basic(@free)
      assert_response :success

      get api_me_url, headers: unknown_basic(49)
      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "Rate limit"

      get api_me_url, headers: unknown_basic(50)
      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "sign-in attempts"

      get api_me_url, headers: basic(@premium)
      assert_response :success
    end

    test "past 50 failures from an IP uncached logins get 429 without bcrypt while cached ones still pass" do
      get api_me_url, headers: basic(@premium)
      assert_response :success
      50.times { |index| get api_me_url, headers: unknown_basic(index) }
      travel 1.minute
      fresh = create(:user, :premium)
      calls = 0
      original = User.method(:authenticate_by)
      User.define_singleton_method(:authenticate_by) { |**args| (calls += 1) && original.call(**args) }

      get api_me_url, headers: basic(fresh)
      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "sign-in attempts"
      get api_me_url, headers: unknown_basic(51)
      assert_response :too_many_requests
      assert_equal 0, calls

      get api_me_url, headers: basic(@premium)
      assert_response :success
    ensure
      User.singleton_class.remove_method(:authenticate_by)
    end

    test "sign-in throttle rejections do not use up the anonymous daily read quota" do
      Rails.cache.write("access/api-auth-failures/127.0.0.1/#{Access.bucket(10.minutes).first}", 50, expires_in: 10.minutes)

      get api_me_url, headers: unknown_basic(1)

      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "sign-in attempts"
      assert_nil response.headers["X-RateLimit-Limit"]
      assert_equal 0, Access.count("api/day/ip/127.0.0.1", period: 1.day)
      assert_equal 0, Access.count("api/minute/ip/127.0.0.1", period: 1.minute)
    end

    test "an exhausted daily cap wins over a short window rejection when it waits longer" do
      Rails.cache.write("access/api/day/ip/127.0.0.1/#{Access.bucket(1.day).first}", 50, expires_in: 1.day)
      Rails.cache.write("access/api/minute/ip/127.0.0.1/#{Access.bucket(1.minute).first}", 5, expires_in: 1.minute)

      get api_canonical_roasters_url

      assert_response :too_many_requests
      assert_includes response.parsed_body["error"], "50 requests per day"
      assert_equal (Time.utc(2026, 6, 2) - Time.current).to_i.to_s, response.headers["Retry-After"]
      assert_equal 50, Access.count("api/day/ip/127.0.0.1", period: 1.day)
    end

    test "page size is capped at 10 anonymously and 100 otherwise" do
      get api_canonical_roasters_url(items: 100), as: :json
      assert_equal 10, response.parsed_body.dig("paging", "limit")

      get api_canonical_roasters_url(items: 100), headers: basic(@free), as: :json
      assert_equal 100, response.parsed_body.dig("paging", "limit")
    end

    test "anonymous community listing shows 24 hours of public shots and only filters by user_id" do
      recent = create(:shot, user: @owner, public: true, created_at: 23.hours.ago)
      create(:shot, user: @owner, public: true, created_at: 25.hours.ago)

      get api_shots_url(user_id: @owner.id), as: :json
      assert_response :success
      assert_equal [recent.id], response.parsed_body["data"].pluck("id")

      %i[tags bean_brand profile_title canonical_coffee_bag_id start_date min_enjoyment].each do |filter|
        Rails.cache.clear
        get api_shots_url(filter => "x"), as: :json
        assert_response :forbidden, "expected #{filter} to need an account"
        assert_equal premium_index_url, response.parsed_body["upgrade_url"]
      end
    end

    test "free community listing shows 2 weeks and premium shows everything" do
      week = create(:shot, user: @owner, public: true, created_at: 13.days.ago)
      month = create(:shot, user: @owner, public: true, created_at: 15.days.ago)

      get api_shots_url(community: 1), headers: basic(@free), as: :json
      assert_equal [week.id], response.parsed_body["data"].pluck("id")

      get api_shots_url(community: 1), headers: basic(@premium), as: :json
      assert_equal [week.id, month.id].sort, response.parsed_body["data"].pluck("id").sort
    end

    test "own shots follow the 1 month window for free accounts" do
      inside = create(:shot, user: @free, created_at: 27.days.ago)
      create(:shot, user: @free, created_at: 32.days.ago)

      get api_shots_url, headers: basic(@free), as: :json

      assert_equal [inside.id], response.parsed_body["data"].pluck("id")
    end

    test "own public shots outside two weeks do not appear in the community API" do
      create(:shot, user: @free, public: true, created_at: 20.days.ago)

      get api_shots_url(community: 1, user_id: @free.id), headers: basic(@free)

      assert_response :success
      assert_empty response.parsed_body["data"]
    end

    test "anonymous show and download degrade to the essentials response, free accounts keep telemetry" do
      shot = create(:shot, :with_shot_data, user: @owner, public: true)

      [{}, {essentials: 1}, {format: "decent"}].each do |params|
        Rails.cache.clear
        get api_shot_url(shot, **params), as: :json
        assert_response :success, params.inspect
        assert_equal shot.id, response.parsed_body["id"]
        assert_not (response.parsed_body.keys & %w[data timeframe brewdata]).any?, params.inspect
      end

      Rails.cache.clear
      get api_shot_download_url(shot), as: :json
      assert_response :success
      assert_not (response.parsed_body.keys & %w[data timeframe brewdata]).any?

      Rails.cache.clear
      get api_shot_url(shot), headers: basic(@free), as: :json
      assert_equal [0, 1], response.parsed_body["timeframe"]
    end

    test "anonymous Beanconqueror format on show and download falls back to the essentials response" do
      shot = create(:shot, :with_shot_data, user: @owner, public: true)

      [api_shot_url(shot, format: "beanconqueror"), api_shot_url(shot, format: "beanconqueror", essentials: 1), api_shot_download_url(shot, format: "beanconqueror")].each do |url|
        Rails.cache.clear
        get url, as: :json
        assert_response :success, url
        assert_equal shot.id, response.parsed_body["id"]
        assert_not (response.parsed_body.keys & %w[data timeframe brewdata meta bean mill brew]).any?, url
      end
    end

    test "registered free accounts get telemetry in every format" do
      shot = create(:shot, :with_shot_data, user: @owner, public: true)

      get api_shot_url(shot), headers: basic(@free), as: :json
      assert_response :success
      assert_equal [0, 1], response.parsed_body["timeframe"]

      get api_shot_url(shot, format: "beanconqueror"), headers: basic(@free), as: :json
      assert_response :success
      assert_equal shot.id, response.parsed_body.dig("meta", "visualizer", "shot_id")
    end

    test "anonymous full falls back to summaries while accounts get full items and share the account limits" do
      create(:shot, user: @owner, public: true)

      get api_shots_url(full: 1), as: :json
      assert_response :success
      assert_equal %w[clock id updated_at], response.parsed_body["data"].first.keys.sort

      get api_shots_url(full: 1, community: 1), headers: basic(@free), as: :json
      assert_response :success
      assert_equal 1, response.parsed_body["data"].size
      assert_includes response.parsed_body["data"].first.keys, "profile_title"
    end

    test "Beanconqueror redirect codes from a signed-in user allow anonymous imports within the anonymous quota" do
      shot = Shot.from_file(@owner, Rails.root.join("test/files/beanconqueror.json").read)
      shot.save!
      sign_in(@free)
      get beanconqueror_shot_url(shot)
      assert_response :redirect
      target = URI.parse(response.location)
      delete session_url
      assert_equal "beanconqueror.com", target.host
      code = URI.decode_www_form(target.query).to_h.fetch("visualizerShare")

      get shared_api_shots_url(code:, format: "decent"), as: :json
      assert_response :success
      assert_equal shot.id, response.parsed_body["id"]
      assert_not response.parsed_body.key?("brewdata")

      get shared_api_shots_url(code:, with_data: 1), as: :json
      assert_response :success
      assert_equal shot.shot_data.brewdata, response.parsed_body.fetch("brewdata")

      get shared_api_shots_url(code:, format: "beanconqueror"), as: :json
      assert_response :success
      assert_equal shot.shot_data.brewdata, response.parsed_body.fetch("brewdata")

      get shared_api_shots_url(code: "INVALID", with_data: 1), as: :json
      assert_response :not_found
      get shared_api_shots_url(format: "beanconqueror"), as: :json
      assert_response :not_found

      get shared_api_shots_url(code:, with_data: 1), as: :json
      assert_response :too_many_requests
    end

    test "profile downloads need an account" do
      shot = create(:shot, :with_shot_data, user: @owner, public: true, shot_data: ShotData.new(data: {"espresso_weight" => [0, 1]}, timeframe: [0, 1], profile_fields: {"label" => "Foo"}))
      shot.update!(has_profile: true)

      get api_shot_profile_url(shot, format: :csv)
      assert_response :forbidden
      assert_equal premium_index_url, response.parsed_body["upgrade_url"]

      get api_shot_profile_url(shot, format: :csv), headers: basic(@free)
      assert_response :success
      assert_equal "text/csv", response.media_type
    end

    private

    def assert_rate_limit_headers(limit, remaining, reset)
      assert_equal [limit, remaining, reset.to_i].map(&:to_s), response.headers.values_at("X-RateLimit-Limit", "X-RateLimit-Remaining", "X-RateLimit-Reset")
    end

    def basic(user, password = "password")
      {"HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(user.email, password)}
    end

    def unknown_basic(index)
      {"HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials("unknown-#{index}@example.com", "wrong")}
    end

    def bearer(user, scopes)
      app = Doorkeeper::Application.create!(name: "Own Test App", owner: user, redirect_uri: "https://example.com/callback")
      token = Doorkeeper::AccessToken.create!(application: app, resource_owner_id: user.id, scopes:, expires_in: 1.week)
      {"Authorization" => "Bearer #{token.plaintext_token}"}
    end
  end
end
