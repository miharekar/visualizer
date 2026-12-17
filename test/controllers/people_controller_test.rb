require "test_helper"

class PeopleControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! "example.com"
  end

  test "show paginates without exposing start times" do
    user = create(:user, :public, :premium, hide_shot_times: true)
    shots = 21.times.map { create(:shot, user:, public: true, start_time: (it + 1).minutes.ago) }

    get person_url(user.slug, format: :turbo_stream)

    assert_response :success
    frame = assert_select("turbo-stream[action='replace'][target='cursor'] turbo-frame#cursor[src]").first
    query = Rack::Utils.parse_query(URI.parse(frame["src"]).query)
    assert_equal shots[-2].id, query["before_id"]
    assert_no_match(/\d{4}-\d{2}-\d{2}/, query["before"])
    assert_equal shots[-2].start_time.to_i, Paginatable.decrypt_time(query["before"]).to_i

    get frame["src"], headers: {"Turbo-Frame" => "cursor"}

    assert_response :success
    assert_select "#shot_#{shots.last.id}"
  end

  test "show rejects a crafted before time" do
    user = create(:user, :public, hide_shot_times: true)
    create(:shot, user:, public: true, start_time: 1.hour.ago)

    get person_url(user.slug, format: :turbo_stream, before: 1.day.ago.iso8601)

    assert_response :bad_request
  end

  test "show redirects a public user's id to their slug" do
    user = create(:user, :public)

    get person_url(user.id)

    assert_redirected_to person_url(user.slug)
    assert_response :moved_permanently
  end

  test "show does not reveal the slug of a private user by id" do
    user = create(:user, :public)
    user.update!(public: false)

    get person_url(user.id)

    assert_redirected_to community_index_url
    assert_not_includes response.location, user.slug
  end

  test "feed redirects a public user's id to their slug" do
    user = create(:user, :public)

    get feed_person_url(user.id)

    assert_redirected_to feed_person_url(user.slug)
    assert_response :moved_permanently
  end

  test "feed does not reveal the slug of a private user by id" do
    user = create(:user, :public)
    user.update!(public: false)

    get feed_person_url(user.id)

    assert_response :not_found
  end

  test "show tells viewers a user's older shots are hidden" do
    user = create(:user, :public)
    create(:shot, user:, public: true, created_at: 2.months.ago)

    get person_url(user.slug)

    assert_response :success
    assert_select "h2", text: /Older shots are\s+hidden/
    assert_select "strong", text: "1 shot"
    assert_select "main h2 ~ p", text: /\A#{Regexp.escape(user.display_name)} has 1 shot/
  end

  test "show says no shots yet for a user without any shots" do
    user = create(:user, :public)

    get person_url(user.slug)

    assert_response :success
    assert_includes response.body, "No shots yet"
    assert_select "h2", text: /Older shots are\s+hidden/, count: 0
  end

  test "show escapes the display name in the older shots card" do
    user = create(:user, :public, name: "<img src=x onerror=alert(1)>")
    create(:shot, user:, public: true, created_at: 2.months.ago)

    get person_url(user.slug)

    assert_response :success
    assert_select "main h2 ~ p", text: /\A<img src=x onerror=alert\(1\)> has 1 shot/
    assert_select "img[src=x]", count: 0
    assert_select "main h2 ~ p span.whitespace-nowrap", text: "7-day"
  end

  test "show replaces the premium banner with the card when only older shots are hidden" do
    user = create(:user, :public)
    2.times { create(:shot, user:, public: true, created_at: 2.months.ago) }

    get person_url(user.slug)

    assert_response :success
    assert_select "h2", text: /Older shots are\s+hidden/
    assert_select "strong", text: /shots uploaded over 24 hours ago are hidden/, count: 0
  end

  test "show keeps the premium banner when recent shots are visible" do
    user = create(:user, :public)
    create(:shot, user:, public: true)
    2.times { create(:shot, user:, public: true, created_at: 2.months.ago) }

    get person_url(user.slug)

    assert_response :success
    assert_select "strong", text: /shots uploaded over 24 hours ago are hidden/
    assert_select "h2", text: /Older shots are\s+hidden/, count: 0
  end

  test "show and feed cut off by upload date per tier" do
    user = create(:user, :public, :premium)
    recent = create(:shot, user:, public: true, created_at: 1.hour.ago)
    last_week = create(:shot, user:, public: true, created_at: 7.days.ago)
    last_month = create(:shot, user:, public: true, created_at: 3.weeks.ago)
    create(:shot, user:, public: true, created_at: 4.weeks.ago)

    get person_url(user.slug)
    assert_select "#shot_#{recent.id}"
    assert_select "#shot_#{last_week.id}", count: 0

    get feed_person_url(user.slug, format: :rss)
    assert_includes response.body, recent.id
    assert_not_includes response.body, last_week.id

    sign_in(create(:user))
    get person_url(user.slug)
    assert_select "#shot_#{last_week.id}"
    assert_select "#shot_#{last_month.id}", count: 0
    assert_select "strong", text: /2 shots uploaded over 2 weeks ago are hidden/

    sign_in(create(:user, :premium))
    get person_url(user.slug)
    assert_select "#shot_#{last_month.id}"
  end

  test "public profile and RSS hide private shots from other users" do
    owner = create(:user, :public, :premium).reload
    public_shot = create(:shot, user: owner, public: true)
    private_shot = create(:shot, user: owner, public: false, created_at: 40.days.ago)
    create(:shot, user: owner, public: false, created_at: 35.days.ago)
    assert_not private_shot.reload.public?

    sign_in(create(:user))
    get person_url(owner.slug)
    assert_select "#shot_#{public_shot.id}"
    assert_select "strong", text: /shots (uploaded .* )?are hidden/, count: 0

    sign_in(create(:user, :premium))
    get person_url(owner.slug)
    assert_select "#shot_#{private_shot.id}", count: 0

    get feed_person_url(owner.slug, format: :rss)
    assert_includes response.body, public_shot.id
    assert_not_includes response.body, private_shot.id
  end
end
