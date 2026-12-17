require "test_helper"

class Shots::ProfilesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @owner = create(:user, :public)
    @shot = create(:shot, :with_shot_data, user: @owner, public: true, duration: 30, shot_data: ShotData.new(data: {"espresso_weight" => [0, 1]}, timeframe: [0, 1], profile_fields: {"label" => "Foo"}))
    @shot.update!(has_profile: true)
  end

  test "signed-out visitors are sent to sign in" do
    get shot_profile_url(@shot, format: :csv)

    assert_redirected_to new_session_url
  end

  test "a signed-in free user downloads CSV and JSON profiles with the session cookie" do
    sign_in(create(:user))

    get shot_profile_url(@shot, format: :csv)
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_match(/attachment/, response.headers["Content-Disposition"])

    get shot_profile_url(@shot, format: :json)
    assert_response :success
    assert_equal "application/json", response.media_type
  end

  test "a missing profile or shot redirects with an alert" do
    sign_in(create(:user))
    manual = create(:shot, user: @owner)

    get shot_profile_url(manual)
    assert_redirected_to shot_url(manual)
    assert_equal "Shot does not have a profile.", flash[:alert]

    get shot_profile_url("missing")
    assert_redirected_to root_url
  end

  test "the shot page links to the session-authenticated download" do
    sign_in(create(:user))

    get shot_url(@shot)

    assert_select "a[title='Download CSV profile'][href=?]", shot_profile_path(@shot, format: :csv)
  end

  test "downloads are limited to 30 per minute per user" do
    travel_to Time.utc(2026, 6, 1, 12, 0, 5)
    user = create(:user)
    sign_in(user)

    30.times do
      get shot_profile_url(@shot, format: :csv)
      assert_response :success
    end
    get shot_profile_url(@shot, format: :csv)
    assert_redirected_to shots_url
    assert_equal "Too many downloads. Please try again later.", flash[:alert]

    sign_in(create(:user))
    get shot_profile_url(@shot, format: :csv)
    assert_response :success
  end
end
