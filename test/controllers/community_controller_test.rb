require "test_helper"

class CommunityControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! "example.com"
  end

  test "index directs JSON requests to the API documentation" do
    get community_index_url(format: :json)

    assert_response :not_acceptable
    assert_equal "application/json", response.media_type
    assert_equal({
      "error" => "This is not an API endpoint.",
      "api_docs" => "https://apidocs.visualizer.coffee"
    }, response.parsed_body)
  end

  test "autocomplete directs JSON requests to the API documentation" do
    user = create(:user, public: true, name: "Zebra Brewer")
    sign_in(create(:user))

    get autocomplete_community_index_url(filter: :user, q: user.name, format: :json)

    assert_response :not_acceptable
    assert_equal "application/json", response.media_type
    assert_equal({
      "error" => "This is not an API endpoint.",
      "api_docs" => "https://apidocs.visualizer.coffee"
    }, response.parsed_body)
  end

  test "autocomplete renders HTML for stimulus-autocomplete" do
    user = create(:user, public: true, name: "Zebra Brewer")
    sign_in(create(:user))

    get autocomplete_community_index_url(filter: :user, q: "zebra"), headers: {"Accept" => "*/*", "X-Requested-With" => "XMLHttpRequest"}

    assert_response :success
    assert_equal "text/html", response.media_type
    assert_select "li[role=option][data-autocomplete-value='#{user.id}']", text: /Zebra Brewer/
  end

  test "autocomplete rejects unknown filters" do
    sign_in(create(:user))
    get autocomplete_community_index_url(filter: :secret_key, q: "a")

    assert_response :not_found
  end

  test "index banner turbo frame ignores routing override params" do
    sign_in(create(:user))
    get "/community?script_name=%2Fprofile%2Freset_chart_settings%3F&only_path=false&host=evil.example&bean_brand=April"

    assert_response :success
    frame = css_select("turbo-frame#banner[src]").first
    assert_not_nil frame
    assert frame["src"].start_with?("/community/banner?")
    assert_not_includes frame["src"], "evil.example"
    assert_not_includes frame["src"], "reset_chart_settings"
  end

  test "index renders HTML search with wildcard accept" do
    shot = create(:shot, public: true)
    sign_in(create(:user))

    get community_index_url(commit: "Search", user_id: shot.user_id), headers: {"Accept" => "*/*"}

    assert_response :success
    assert_equal "text/html", response.media_type
    assert_select "#shot_#{shot.id}"
  end

  test "index filters by values too short for trigram indexes" do
    shot = create(:shot, public: true, profile_title: "lc blooming")
    other_shot = create(:shot, public: true, profile_title: "Default")
    sign_in(create(:user))

    get community_index_url(commit: "Search", profile_title: "LC")

    assert_response :success
    assert_select "#shot_#{shot.id}"
    assert_select "#shot_#{other_shot.id}", count: 0
  end

  test "index renders Turbo Stream pagination and retains filters" do
    user = create(:user, :premium)
    shots = 21.times.map { create(:shot, user:, public: true, start_time: (it + 1).minutes.ago) }
    other_shot = create(:shot, public: true)
    sign_in(create(:user))

    get community_index_url(format: :turbo_stream, commit: "Search", user_id: user.id, before: Paginatable.encrypt_time(Time.current), before_id: SecureRandom.uuid), headers: {"Turbo-Frame" => "cursor"}

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action='append'][target='shots']" do
      assert_select "#shot_#{shots.first.id}"
      assert_select "#shot_#{shots.last.id}", count: 0
      assert_select "#shot_#{other_shot.id}", count: 0
    end
    frames = assert_select "turbo-stream[action='replace'][target='cursor'] turbo-frame#cursor[src]"
    next_page = URI.parse(frames.first["src"])
    query = Rack::Utils.parse_query(next_page.query)
    assert_equal "/community", next_page.path
    assert_equal "turbo_stream", query["format"]
    assert_equal user.id, query["user_id"]
    assert_equal "Search", query["commit"]
    assert_no_match(/\d{4}-\d{2}-\d{2}/, query["before"])
    assert_equal shots[-2].start_time.to_i, Paginatable.decrypt_time(query["before"]).to_i
    assert_equal shots[-2].id, query["before_id"]

    get frames.first["src"], headers: {"Turbo-Frame" => "cursor"}

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action='append'][target='shots'] #shot_#{shots.last.id}"
    assert_select "turbo-stream[action='replace'][target='cursor'] turbo-frame#cursor", text: "You've reached the end." do
      assert_select "[src]", count: 0
    end
  end

  test "index lists the last 2 weeks for a free user and the last 24 hours for anonymous visitors" do
    today = create(:shot, public: true)
    last_week = create(:shot, public: true, created_at: 7.days.ago)
    last_month = create(:shot, public: true, created_at: 3.weeks.ago)

    get community_index_url
    assert_response :success
    assert_select "#shot_#{today.id}"
    assert_select "#shot_#{last_week.id}", count: 0

    sign_in(create(:user))
    get community_index_url
    assert_select "#shot_#{today.id}"
    assert_select "#shot_#{last_week.id}"
    assert_select "#shot_#{last_month.id}", count: 0

    sign_in(create(:user, :premium))
    get community_index_url
    assert_select "#shot_#{last_month.id}"
  end

  test "index asks anonymous visitors to sign in to search" do
    get community_index_url(profile_title: "zzz")

    assert_redirected_to new_session_url

    get banner_community_index_url(profile_title: "zzz")
    assert_response :unauthorized

    get autocomplete_community_index_url(filter: :user, q: "a")
    assert_response :unauthorized
  end

  test "community window applies to own private and public shots" do
    user = create(:user)
    recent = create(:shot, user:, public: false, created_at: 1.week.ago)
    old_private = create(:shot, user:, public: false, created_at: 3.weeks.ago)
    old_public = create(:shot, user:, public: true, created_at: 3.weeks.ago)
    sign_in(user)

    get community_index_url

    assert_select "#shot_#{recent.id}"
    assert_select "#shot_#{old_private.id}", count: 0
    assert_select "#shot_#{old_public.id}", count: 0
  end

  test "index shows no shots found after a free user searches" do
    sign_in(create(:user))

    get community_index_url(commit: "Search", profile_title: "zzz-no-such-profile")

    assert_response :success
    assert_includes response.body, "No shots found"
    assert_select "h2", text: /everyone\s+brewing/, count: 0
  end

  test "banner shares one cached count across users and counts only public shots" do
    original = Rails.cache
    old = 2.months.ago
    create(:shot, public: true, created_at: old)
    create(:shot, public: true, created_at: old)
    users = 3.times.map { create(:user) }
    users.each { create(:shot, user: it, public: false, created_at: old) }
    counts = []
    callback = ->(*, payload) { counts << payload[:sql] if payload[:sql].match?(/SELECT COUNT.*FROM "shots"/i) }

    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      users.each do |user|
        sign_in(user)
        get banner_community_index_url(commit: "Search")

        assert_response :success
        assert_select "strong", text: "2 shots uploaded over 2 weeks ago are hidden."
      end
    end

    assert_equal 1, counts.size
  ensure
    Rails.cache = original
  end

  test "banner cache is keyed by tier so a free user never sees the anonymous visitor's count" do
    original = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    2.times { create(:shot, public: true, created_at: 3.days.ago) }
    create(:shot, public: true, created_at: 20.days.ago)

    get banner_community_index_url
    assert_select "strong", text: "3 shots uploaded over 24 hours ago are hidden."

    sign_in(create(:user))
    get banner_community_index_url
    assert_select "strong", text: /3 shots/, count: 0
    assert_select "strong", text: /uploaded over 2 weeks ago are hidden/, count: 0
  ensure
    Rails.cache = original
  end

  test "index does not prompt a premium user" do
    sign_in(create(:user, :premium))

    get community_index_url

    assert_response :success
    assert_select "h2", text: /everyone\s+brewing/, count: 0
    assert_includes response.body, "No shots found"
  end
end
