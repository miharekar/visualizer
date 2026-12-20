require "test_helper"

class PersonalAccessTokensControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! "example.com"
    @user = create(:user, :premium)
    sign_in(@user)
  end

  test "create shows the secret once and stores only a hash" do
    assert_difference -> { @user.personal_access_tokens.count }, 1 do
      post personal_access_tokens_url, params: {name: "Laptop", scopes: %w[read upload], lifetime: "30"}
    end

    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    secret = css_select("#token").first["value"]
    token = @user.personal_access_tokens.sole
    assert_equal "Laptop", token.name
    assert_equal "read upload", token.scopes.to_s
    assert_equal 30.days.to_i, token.expires_in
    assert_nil token.application_id
    assert_nil token.refresh_token
    assert_not_equal secret, token.token
    assert_equal token, Doorkeeper::AccessToken.by_token(secret)

    get edit_profile_url
    assert_not_includes response.body, secret
    assert_includes response.body, "Laptop"
  end

  test "lifetime defaults to 30 days and ignores unknown values" do
    post personal_access_tokens_url, params: {name: "Laptop", scopes: %w[read], lifetime: "9999"}

    assert_equal 30.days.to_i, @user.personal_access_tokens.sole.expires_in
  end

  test "new renders the form" do
    get new_personal_access_token_url

    assert_response :success
    assert_select "input[name=name]"
    assert_select "input[name='scopes[]']", count: 3
    assert_select "select[name=lifetime] option[selected]", text: "30 days"
  end

  test "validation errors re-render the form with what was entered" do
    assert_no_difference -> { Doorkeeper::AccessToken.count } do
      post personal_access_tokens_url, params: {name: "", scopes: %w[read]}
      assert_response :unprocessable_content
      assert_select "p.text-red-500", /Name is required/

      post personal_access_tokens_url, params: {name: "a" * 61, scopes: %w[read]}
      assert_response :unprocessable_content
      assert_select "p.text-red-500", /60 characters or fewer/

      post personal_access_tokens_url, params: {name: "Laptop", scopes: %w[admin], lifetime: "365"}
      assert_response :unprocessable_content
      assert_select "p.text-red-500", /at least one permission/
      assert_select "input[name=name][value=Laptop]"
      assert_select "select[name=lifetime] option[selected]", text: "1 year"

      post personal_access_tokens_url, params: {name: "Laptop"}
      assert_response :unprocessable_content
    end
  end

  test "free users can create one token with any lifetime" do
    free = create(:user)
    sign_in(free)

    get new_personal_access_token_url
    assert_response :success
    assert_select "select[name=lifetime] option", count: 3
    assert_select "select[name=lifetime] option[selected]", text: "30 days"

    assert_difference -> { free.personal_access_tokens.count }, 1 do
      post personal_access_tokens_url, params: {name: "Laptop", scopes: %w[read], lifetime: "365"}
    end
    assert_response :success
    assert_equal 365.days.to_i, free.personal_access_tokens.sole.expires_in

    assert_no_difference -> { Doorkeeper::AccessToken.count } do
      post personal_access_tokens_url, params: {name: "Another", scopes: %w[read]}
    end
    assert_redirected_to edit_profile_url
  end

  test "free users can't create a second active token" do
    free = create(:user)
    sign_in(free)
    create_token(free, expires_in: 30.days.to_i)

    get new_personal_access_token_url
    assert_redirected_to edit_profile_url
    assert_no_difference -> { Doorkeeper::AccessToken.count } do
      post personal_access_tokens_url, params: {name: "Another", scopes: %w[read]}
    end
    assert_redirected_to edit_profile_url
  end

  test "free users can create a new token once the old one is revoked or expired" do
    free = create(:user)
    sign_in(free)
    create_token(free, expires_in: 30.days.to_i).revoke
    create_token(free, expires_in: 30.days.to_i, created_at: 40.days.ago)

    assert_difference -> { Doorkeeper::AccessToken.count }, 1 do
      post personal_access_tokens_url, params: {name: "Again", scopes: %w[read]}
    end
  end

  test "premium users can create several tokens and a 365-day one" do
    assert_difference -> { @user.personal_access_tokens.count }, 2 do
      post personal_access_tokens_url, params: {name: "One", scopes: %w[read], lifetime: "365"}
      post personal_access_tokens_url, params: {name: "Two", scopes: %w[read]}
    end
    assert_equal [30.days.to_i, 365.days.to_i], @user.personal_access_tokens.pluck(:expires_in).sort
  end

  test "grandfathered developers without Premium get one token but can still register apps" do
    developer = create(:user, developer: true)
    sign_in(developer)

    post personal_access_tokens_url, params: {name: "Laptop", scopes: %w[read]}
    assert_response :success
    post personal_access_tokens_url, params: {name: "Second", scopes: %w[read]}
    assert_redirected_to edit_profile_url
    assert_equal 1, developer.personal_access_tokens.count

    assert_difference -> { developer.oauth_applications.count }, 1 do
      post oauth_applications_url, params: {doorkeeper_application: {name: "App", redirect_uri: "https://example.com/callback", scopes: "read"}}
    end
  end

  test "create is rate limited" do
    5.times { post personal_access_tokens_url, params: {name: "Laptop", scopes: %w[read]} }
    post personal_access_tokens_url, params: {name: "Laptop", scopes: %w[read]}

    assert_redirected_to edit_profile_url
    assert_equal 5, @user.personal_access_tokens.count
  end

  test "owner can revoke even after premium ends" do
    token = create_token(@user)
    @user.update!(premium_expires_at: 1.month.ago)

    delete personal_access_token_url(token)

    assert_redirected_to edit_profile_url
    assert token.reload.revoked?
  end

  test "can't revoke someone else's token or an app token" do
    other_token = create_token(create(:user, :premium))
    app = Doorkeeper::Application.create!(name: "App", owner: @user, redirect_uri: "https://example.com/cb")
    app_token = Doorkeeper::AccessToken.create!(application: app, resource_owner_id: @user.id, expires_in: 1.week)

    delete personal_access_token_url(other_token)
    assert_response :not_found
    delete personal_access_token_url(app_token)
    assert_response :not_found
    assert_not other_token.reload.revoked?
    assert_not app_token.reload.revoked?
  end

  test "settings list only active personal tokens and personal tokens are not authorized applications" do
    create_token(@user, name: "Active")
    create_token(@user, name: "Revoked").revoke
    create_token(@user, name: "Expired", created_at: 100.days.ago)

    get edit_profile_url

    assert_includes response.body, "Active"
    assert_not_includes response.body, "Revoked"
    assert_not_includes response.body, "Expired"
    assert_empty Doorkeeper.config.application_model.authorized_for(@user)
  end

  test "lapsed users still see and can revoke their active tokens in settings" do
    token = create_token(@user, name: "Still active")
    @user.update!(premium_expires_at: 1.month.ago)

    get edit_profile_url

    assert_includes response.body, "Still active"
    assert_select "a[href='#{personal_access_token_path(token)}']", text: "Revoke"
    assert_select "a[href='#{new_personal_access_token_path}']", count: 0
  end

  test "free users without a token see the button and the premium note" do
    sign_in(create(:user))

    get edit_profile_url

    assert_select "a[href='#{new_personal_access_token_path}']"
    assert_select "a[href='#{premium_index_path}']", text: "Premium"
    assert_includes response.body, "Free accounts include one active token."
  end

  test "free users with a token see the note but no button" do
    free = create(:user)
    create_token(free, expires_in: 30.days.to_i)
    sign_in(free)

    get edit_profile_url

    assert_select "a[href='#{new_personal_access_token_path}']", count: 0
    assert_includes response.body, "Free accounts include one active token."
    assert_includes response.body, "Revoke it to create a new one"
  end

  test "token info works for personal tokens of any scope" do
    token = create_token(@user, scopes: "upload")

    get "/oauth/token/info", headers: {"Authorization" => "Bearer #{token.plaintext_token}"}

    assert_response :success
    assert_equal ["upload"], response.parsed_body["scope"]
    assert_nil response.parsed_body.dig("application", "uid")
  end

  test "introspection endpoint is disabled" do
    app = Doorkeeper::Application.create!(name: "App", owner: @user, redirect_uri: "https://example.com/cb")
    token = create_token(@user)

    post "/oauth/introspect", params: {token: token.plaintext_token, client_id: app.uid, client_secret: app.plaintext_secret}

    assert_not_equal 200, response.status
  end

  private

  def create_token(user, name: "Token", **attributes)
    Doorkeeper::AccessToken.create!(resource_owner_id: user.id, name:, scopes: "read", expires_in: 90.days.to_i, **attributes)
  end
end
