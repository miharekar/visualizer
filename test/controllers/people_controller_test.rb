require "test_helper"

class PeopleControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! "example.com"
  end

  test "show paginates without exposing start times" do
    user = create(:user, :public, hide_shot_times: true)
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
    assert_select "strong", text: /shots uploaded over a month ago are hidden/, count: 0
  end

  test "show keeps the premium banner when recent shots are visible" do
    user = create(:user, :public)
    create(:shot, user:, public: true)
    2.times { create(:shot, user:, public: true, created_at: 2.months.ago) }

    get person_url(user.slug)

    assert_response :success
    assert_select "strong", text: /shots uploaded over a month ago are hidden/
    assert_select "h2", text: /Older shots are\s+hidden/, count: 0
  end
end
