require "test_helper"

class ApplicationCable::ConnectionTest < ActionCable::Connection::TestCase
  test "connects an active user" do
    user = create(:user)

    cookies.signed[:session_id] = user.sessions.create!(user_agent: "test", ip_address: "127.0.0.1").id
    connect

    assert_equal user, connection.current_user
  end

  test "rejects an unconfirmed user" do
    user = create(:user, :unconfirmed)

    cookies.signed[:session_id] = user.sessions.create!(user_agent: "test", ip_address: "127.0.0.1").id

    assert_reject_connection { connect }
  end

  test "rejects a disabled user" do
    user = create(:user, :disabled)

    cookies.signed[:session_id] = user.sessions.create!(user_agent: "test", ip_address: "127.0.0.1").id

    assert_reject_connection { connect }
  end

  test "rejects a missing session" do
    assert_reject_connection { connect }
  end
end
