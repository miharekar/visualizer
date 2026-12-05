require "test_helper"

class ProfilesControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! "example.com"
    @user = create(:user)
    @user.avatar.attach(png_upload)
    @saved_blob = @user.avatar_attachment.blob
    sign_in(@user)
  end

  test "update keeps the saved avatar when a new avatar comes with invalid fields" do
    patch profile_url, params: invalid_params

    assert_response :success
    assert_equal "text/html", response.media_type
    assert_saved_avatar_rendered
  end

  test "update keeps the saved avatar in the Turbo Stream response" do
    patch profile_url, params: invalid_params, headers: {"Accept" => "text/vnd.turbo-stream.html"}

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_saved_avatar_rendered
  end

  test "update toggles coffee management for premium users" do
    @user.update!(premium_expires_at: 1.week.from_now)

    patch profile_url, params: {user: {coffee_management: "on"}}
    assert @user.reload.coffee_management_on?

    patch profile_url, params: {user: {coffee_management: "off"}}
    assert @user.reload.coffee_management_off?
  end

  test "update ignores any coffee management value other than on or off" do
    @user.update!(premium_expires_at: 1.week.from_now, coffee_management: "on")

    patch profile_url, params: {user: {coffee_management: "suspended"}}
    assert @user.reload.coffee_management_on?

    patch profile_url, params: {user: {coffee_management: "bogus"}}
    assert @user.reload.coffee_management_on?
  end

  test "update ignores coffee management for non-premium users" do
    patch profile_url, params: {user: {coffee_management: "on"}}

    assert @user.reload.coffee_management_off?
  end

  test "edit shows coffee management checked unless off" do
    @user.update!(premium_expires_at: 1.week.from_now, coffee_management: "on")

    get edit_profile_url

    assert_select "input[type=checkbox][name='user[coffee_management]'][value=on][checked]"
  end

  test "edit preselects the Rails zone matching the browser time zone" do
    cookies["browser.timezone"] = "America/New_York"

    get edit_profile_url

    assert_select "select#user_timezone option[selected]", text: "(GMT-05:00) Eastern Time (US & Canada)"
  end

  test "edit leaves the time zone unset when no Rails zone matches the browser" do
    cookies["browser.timezone"] = "Antarctica/Troll"

    get edit_profile_url

    assert_select "select#user_timezone option[selected]", count: 0
    assert_select "select#user_timezone option[value='']", count: 1
  end

  test "saving the profile as rendered does not store the first time zone" do
    cookies["browser.timezone"] = "America/Chicago"
    get edit_profile_url
    value = css_select("select#user_timezone option[selected]").first&.[]("value") || css_select("select#user_timezone option").first["value"]

    patch profile_url, params: {user: {timezone: value}}

    assert_equal "Central Time (US & Canada)", @user.reload.timezone
  end

  test "reset_chart_settings requires DELETE and clears settings" do
    @user.update!(premium_expires_at: 1.week.from_now, chart_settings: {"espresso_pressure" => {"color" => "#000000"}})

    delete reset_chart_settings_profile_url

    assert_redirected_to edit_profile_url
    assert_nil @user.reload.chart_settings
  end

  private

  def invalid_params
    {user: {avatar: png_upload, public: "1", name: "", email_notifications: [""]}}
  end

  def assert_saved_avatar_rendered
    assert_equal @saved_blob, @user.reload.avatar.blob
    assert_includes response.body, @saved_blob.signed_id
  end

  def png_upload
    file = Tempfile.new(["avatar", ".png"], binmode: true)
    file.write("\x89PNG\r\n\x1A\n".b + SecureRandom.random_bytes(16))
    file.rewind
    Rack::Test::UploadedFile.new(file, "image/png", true, original_filename: "avatar.png")
  end
end
