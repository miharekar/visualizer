require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "ignores unverified Cloudflare header when recording client IP" do
    user = create(:user)

    post session_url, params: {email: user.email, password: "password"}, headers: {"CF-Connecting-IP" => "203.0.113.7", "X-Forwarded-For" => "203.0.113.7, 162.158.1.1, 10.0.0.2, 10.0.1.2"}

    assert_equal "162.158.1.1", user.sessions.sole.ip_address
  end

  test "touches active session when last activity is over a day old" do
    user = create(:user)
    sign_in(user)
    session = user.sessions.sole
    session.update_column(:updated_at, 2.days.ago) # rubocop:disable Rails/SkipsModelValidations

    get shots_url

    assert_response :success
    assert_operator session.reload.updated_at, :>, 1.minute.ago
  end

  test "create returns to the requested page" do
    get edit_profile_url
    sign_in(create(:user))

    assert_redirected_to edit_profile_url
  end

  test "create returns to the page a form was submitted from" do
    delete session_url, headers: {"Referer" => edit_profile_url}
    sign_in(create(:user))

    assert_redirected_to edit_profile_url
  end

  test "create never returns to another site" do
    delete session_url, headers: {"Referer" => "https://example.com/phishing"}
    sign_in(create(:user))

    assert_redirected_to shots_url
  end

  test "create redirects back to sign in when the CSRF token is stale" do
    user = create(:user)
    ActionController::Base.allow_forgery_protection = true

    post session_url, params: {email: user.email, password: "password", authenticity_token: "stale"}

    assert_redirected_to new_session_url
    assert_equal "Your session expired. Please try again.", flash[:alert]
    assert_empty user.sessions
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "destroy still rejects a stale CSRF token" do
    user = create(:user)
    sign_in(user)
    ActionController::Base.allow_forgery_protection = true

    delete session_url, params: {authenticity_token: "stale"}

    assert_response :unprocessable_content
    assert_equal 1, user.sessions.count
  ensure
    ActionController::Base.allow_forgery_protection = false
  end
end
