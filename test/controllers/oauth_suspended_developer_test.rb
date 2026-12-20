require "test_helper"

class OauthSuspendedDeveloperTest < ActionDispatch::IntegrationTest
  setup do
    @owner = create(:user, :premium)
    @user = create(:user)
    @application = Doorkeeper::Application.create!(name: "Test App", owner: @owner, redirect_uri: "https://example.com/callback", scopes: "read")
  end

  test "authorize is refused for a suspended owner and allowed again after renewal" do
    @owner.update!(premium_expires_at: 15.days.ago)
    sign_in @user

    get oauth_authorization_url, params: authorization_params
    assert_response :unauthorized
    assert_includes response.body, "not authorized to perform this request"

    @owner.update!(premium_expires_at: 1.week.from_now)
    get oauth_authorization_url, params: authorization_params
    assert_response :success
  end

  test "authorize still works while the owner is within grace" do
    @owner.update!(premium_expires_at: 10.days.ago)
    sign_in @user

    get oauth_authorization_url, params: authorization_params

    assert_response :success
  end

  test "code exchange is refused without consuming the grant" do
    grant = Doorkeeper::AccessGrant.create!(application: @application, resource_owner_id: @user.id, scopes: "read", expires_in: 10.minutes, redirect_uri: @application.redirect_uri)
    @owner.update!(premium_expires_at: 15.days.ago)

    assert_no_difference -> { Doorkeeper::AccessToken.count } do
      post oauth_token_url, params: {grant_type: "authorization_code", code: grant.plaintext_token, redirect_uri: @application.redirect_uri, client_id: @application.uid, client_secret: @application.plaintext_secret}
    end

    assert_response :bad_request
    assert_equal "unauthorized_client", response.parsed_body["error"]
    assert_equal "This app's access to the Visualizer API is paused. Contact the app developer.", response.parsed_body["error_description"]
    assert_not grant.reload.revoked?

    @owner.update!(premium_expires_at: 1.week.from_now)
    post oauth_token_url, params: {grant_type: "authorization_code", code: grant.plaintext_token, redirect_uri: @application.redirect_uri, client_id: @application.uid, client_secret: @application.plaintext_secret}

    assert_response :success
  end

  test "refresh is refused without rotating the refresh token" do
    token = Doorkeeper::AccessToken.create!(application: @application, resource_owner_id: @user.id, scopes: "read", expires_in: 1.week, use_refresh_token: true)
    @owner.update!(premium_expires_at: 15.days.ago)
    params = {grant_type: "refresh_token", refresh_token: token.plaintext_refresh_token, client_id: @application.uid, client_secret: @application.plaintext_secret}

    assert_no_difference -> { Doorkeeper::AccessToken.count } do
      post oauth_token_url, params:
    end

    assert_response :bad_request
    assert_equal "unauthorized_client", response.parsed_body["error"]
    assert_not token.reload.revoked?

    @owner.update!(premium_expires_at: 1.week.from_now)
    post(oauth_token_url, params:)

    assert_response :success
  end

  test "grandfathered developer's app is unaffected" do
    @owner.update!(developer: true, premium_expires_at: 1.year.ago)
    token = Doorkeeper::AccessToken.create!(application: @application, resource_owner_id: @user.id, scopes: "read", expires_in: 1.week, use_refresh_token: true)

    post oauth_token_url, params: {grant_type: "refresh_token", refresh_token: token.plaintext_refresh_token, client_id: @application.uid, client_secret: @application.plaintext_secret}

    assert_response :success
  end

  private

  def authorization_params
    {client_id: @application.uid, redirect_uri: @application.redirect_uri, response_type: "code", scope: "read"}
  end
end
