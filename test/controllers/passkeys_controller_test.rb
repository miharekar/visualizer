require "test_helper"
require "webauthn/fake_client"

class PasskeysControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = WebAuthn::FakeClient.new(Rails.configuration.webauthn_origin)
    @user = create(:user)
    challenge = WebAuthn::Credential.options_for_create(user: {id: @user.webauthn_id, name: @user.email}).challenge
    credential = WebAuthn::Credential.from_create(@client.create(challenge:, user_verified: true))
    credential.verify(challenge, user_verification: true)
    @user.webauthn_credentials.create!(external_id: credential.id, public_key: credential.public_key, nickname: "Phone")
  end

  test "sign in options require user verification" do
    post sign_in_passkeys_url, as: :json

    assert_response :success
    assert_equal "required", response.parsed_body["userVerification"]
  end

  test "callback signs in with user verification" do
    post callback_passkeys_url, params: assertion(user_verified: true), as: :json

    assert_response :success
    assert_equal 1, @user.sessions.count
  end

  test "callback rejects assertions without user verification" do
    post callback_passkeys_url, params: assertion(user_verified: false), as: :json

    assert_response :unauthorized
    assert_empty @user.sessions
  end

  test "callback rejects malformed requests" do
    [{}, {id: "unknown", rawId: "!!!"}, {id: {nested: "id"}}].each do |params|
      post callback_passkeys_url, params:, as: :json
      assert_response :unauthorized
    end
  end

  test "callback is rate limited" do
    10.times do
      post callback_passkeys_url, params: assertion(user_verified: true).merge("id" => "unknown"), as: :json
      assert_response :unauthorized
    end

    post callback_passkeys_url, params: assertion(user_verified: true), as: :json

    assert_response :too_many_requests
    assert_empty @user.sessions
  end

  test "sign in and callback work without a CSRF token" do
    ActionController::Base.allow_forgery_protection = true

    post callback_passkeys_url, params: assertion(user_verified: true), as: :json

    assert_response :success
    assert_equal 1, @user.sessions.count
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "create saves a passkey that can sign in" do
    @client = WebAuthn::FakeClient.new(Rails.configuration.webauthn_origin)
    sign_in(@user)

    post passkeys_url, params: attestation(user_verified: true).merge("nickname" => "Laptop"), as: :json
    assert_response :created
    assert_select "turbo-stream[action=replace][target=passkeys]", text: /Laptop/
    passkey = @user.webauthn_credentials.find_by!(nickname: "Laptop")

    post callback_passkeys_url, params: assertion(user_verified: true), as: :json
    assert_response :success
    assert_not_nil passkey.reload.last_used_at
  end

  test "create names the passkey when the user skips the name" do
    sign_in(@user)

    [nil, " "].each do |nickname|
      post passkeys_url, params: attestation(user_verified: true).merge("nickname" => nickname), as: :json
      assert_response :created
    end

    assert_equal 2, @user.webauthn_credentials.where(nickname: "Passkey").count
  end

  test "create rejects passkeys without user verification" do
    sign_in(@user)

    assert_no_difference -> { WebauthnCredential.count } do
      post passkeys_url, params: attestation(user_verified: false).merge("nickname" => "Laptop"), as: :json
    end

    assert_response :unprocessable_content
  end

  test "destroy removes only own passkeys" do
    passkey = @user.webauthn_credentials.sole
    sign_in(create(:user))
    delete passkey_url(passkey), as: :turbo_stream
    assert_response :not_found

    sign_in(@user)
    delete passkey_url(passkey), as: :turbo_stream
    assert_empty @user.webauthn_credentials.reload
    assert_select "turbo-stream[action=replace][target=passkeys]", text: /You don't have any passkeys registered yet/
  end

  test "options still require a CSRF token" do
    sign_in(@user)
    ActionController::Base.allow_forgery_protection = true

    post options_passkeys_url, as: :json

    assert_response :unprocessable_content
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  private

  def attestation(user_verified:)
    post options_passkeys_url, as: :json
    assert_response :success
    @client.create(challenge: response.parsed_body["challenge"], user_verified:)
  end

  def assertion(user_verified:)
    post sign_in_passkeys_url, as: :json
    assert_response :success
    @client.get(challenge: response.parsed_body["challenge"], user_verified:)
  end
end
