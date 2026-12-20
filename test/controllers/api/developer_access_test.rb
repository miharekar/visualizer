require "test_helper"

module Api
  class DeveloperAccessTest < ActionDispatch::IntegrationTest
    setup do
      @user = create(:user, :premium)
    end

    test "personal token reads, and scope is enforced" do
      get api_me_url, headers: bearer(personal_token(@user, "read")), as: :json
      assert_response :success

      get api_me_url, headers: bearer(personal_token(@user, "upload")), as: :json
      assert_response :forbidden
    end

    test "personal token keeps working within the grace period" do
      headers = bearer(personal_token(@user, "read"))
      @user.update!(premium_expires_at: 13.days.ago)

      get api_me_url, headers:, as: :json

      assert_response :success
    end

    test "personal tokens keep working after the grace period, whatever the lifetime" do
      free = create(:user)
      lapsed = create(:user, premium_expires_at: 15.days.ago)
      grandfathered = create(:user, developer: true, premium_expires_at: 15.days.ago)

      [free, lapsed, grandfathered].each do |user|
        [30, 90, 365].each do |days|
          get api_me_url, headers: bearer(personal_token(user, "read", days.days)), as: :json
          assert_response :success
        end
      end
    end

    test "grandfathered developer's app tokens keep working after grace" do
      developer = create(:user, developer: true, premium_expires_at: 15.days.ago)
      app = Doorkeeper::Application.create!(name: "App", owner: developer, redirect_uri: "https://example.com/cb")
      token = Doorkeeper::AccessToken.create!(application: app, resource_owner_id: create(:user).id, scopes: "read", expires_in: 1.week)

      get api_me_url, headers: bearer(token), as: :json

      assert_response :success
    end

    test "revoked personal token isn't accepted" do
      token = personal_token(@user, "read")
      token.revoke

      get api_me_url, headers: bearer(token), as: :json

      assert_response :unauthorized
    end

    test "oauth app token from a suspended owner is refused, but works again after renewal" do
      owner = create(:user, :premium)
      app = Doorkeeper::Application.create!(name: "App", owner:, redirect_uri: "https://example.com/cb")
      token = Doorkeeper::AccessToken.create!(application: app, resource_owner_id: create(:user).id, scopes: "read", expires_in: 1.week)
      owner.update!(premium_expires_at: 15.days.ago)

      get api_me_url, headers: bearer(token), as: :json
      assert_response :forbidden
      assert_equal "This app's access to the Visualizer API is paused. Contact the app developer.", response.parsed_body["error"]
      assert_not response.parsed_body.key?("upgrade_url")

      get api_shots_url, headers: bearer(token), as: :json
      assert_response :forbidden

      owner.update!(premium_expires_at: 1.month.from_now)
      get api_me_url, headers: bearer(token), as: :json
      assert_response :success
    end

    test "oauth app token from an owner in grace works" do
      owner = create(:user, premium_expires_at: 3.days.ago)
      app = Doorkeeper::Application.create!(name: "App", owner:, redirect_uri: "https://example.com/cb")
      token = Doorkeeper::AccessToken.create!(application: app, resource_owner_id: create(:user).id, scopes: "read", expires_in: 1.week)

      get api_me_url, headers: bearer(token), as: :json

      assert_response :success
    end

    test "basic auth is unaffected" do
      user = create(:user, premium_expires_at: 1.year.ago)

      get api_me_url, headers: {"HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(user.email, "password")}, as: :json

      assert_response :success
    end

    private

    def personal_token(user, scopes, lifetime = 90.days)
      Doorkeeper::AccessToken.create!(resource_owner_id: user.id, name: "Token", scopes:, expires_in: lifetime.to_i)
    end

    def bearer(token)
      {"Authorization" => "Bearer #{token.plaintext_token}"}
    end
  end
end
