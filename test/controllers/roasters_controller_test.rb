require "test_helper"

class RoastersControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! "example.com"
    @user = create(:user, :premium)
    sign_in(@user)
  end

  test "index invites a premium user without roasters to add one" do
    get roasters_url

    assert_response :success
    assert_select "h2", text: /Who roasts your\s+beans\?/
    assert_select "a[href='#{new_roaster_path}']", text: /Add a roaster/
  end

  test "index says no roasters found when the name filter matches nothing" do
    create(:roaster, user: @user)

    get roasters_url(roaster: "zzz")

    assert_response :success
    assert_includes response.body, "No roasters found"
    assert_select "h2", text: /Who roasts your\s+beans\?/, count: 0
  end
end
