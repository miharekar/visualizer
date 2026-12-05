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
end
