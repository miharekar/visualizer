require "test_helper"

class Shots::DetailsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @owner = create(:user, :premium)
    @shot = create(:shot, user: @owner, public: true, bean_brand: "Luma", private_notes: "Only for me", tag_list: "washed")
  end

  test "signed-out visitors are sent to sign in" do
    get shot_details_url(@shot, format: :json)

    assert_redirected_to new_session_url
  end

  test "a signed-in free user copies another user's shot without private notes and without the API quota" do
    sign_in(create(:user))

    get shot_details_url(@shot, format: :json)

    assert_response :success
    assert_equal "Luma", response.parsed_body["bean_brand"]
    assert_not response.parsed_body.key?("private_notes")
    assert_not response.parsed_body.key?("data")
    assert_not response.parsed_body.key?("upgrade_url")
  end

  test "the owner gets their own private notes and tags" do
    sign_in(@owner)

    get shot_details_url(@shot, format: :json)

    assert_equal "Only for me", response.parsed_body["private_notes"]
    assert_equal ["washed"], response.parsed_body["tags"]
  end

  test "a missing shot is a 404" do
    sign_in(@owner)

    get shot_details_url("missing", format: :json)

    assert_response :not_found
  end

  test "the copier is not limited by the anonymous API quota" do
    sign_in(@owner)
    travel_to Time.utc(2026, 6, 1, 12, 0, 5)
    6.times do
      get shot_details_url(@shot, format: :json)
      assert_response :success
    end
  end
end
