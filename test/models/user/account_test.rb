require "test_helper"

class User::AccountTest < ActiveSupport::TestCase
  test "transition graph covers every account status" do
    assert_transition_graph(create(:user), :account_status, User::Account::TRANSITIONS)
  end

  test "confirm activates an unconfirmed user and records the time" do
    user = create(:user, :unconfirmed)

    assert user.confirm
    assert user.reload.active?
    assert_not_nil user.confirmed_at
  end

  test "confirm is a no-op returning true for an active user" do
    user = create(:user)

    assert_no_changes -> { user.reload.confirmed_at } do
      assert user.confirm
    end
  end

  test "confirm refuses a disabled user" do
    user = create(:user, :unconfirmed, :disabled)

    assert_not user.confirm
    assert user.reload.disabled?
    assert_nil user.confirmed_at
  end

  test "disable moves an unconfirmed user to disabled" do
    user = create(:user, :unconfirmed)

    assert user.disable
    assert user.reload.disabled?
    assert_nil user.confirmed_at
  end

  test "disable moves an active user to disabled" do
    user = create(:user)

    assert user.disable
    assert user.reload.disabled?
  end

  test "disable makes the profile private" do
    user = create(:user, :public)

    user.disable

    assert user.reload.disabled?
    assert_not user.public?
  end

  test "enable moves a disabled user to active without touching confirmed_at" do
    user = create(:user, :unconfirmed, :disabled)

    assert user.enable

    assert user.reload.active?
    assert_nil user.confirmed_at
  end

  test "an illegal transition fails validation" do
    user = create(:user)

    assert_not user.update(account_status: "unconfirmed")
    assert_includes user.errors[:account_status], "can't change from active to unconfirmed"
  end

  test "an unknown status is a validation error" do
    user = build(:user, account_status: "bogus")

    assert_not user.valid?
    assert user.errors[:account_status].any?
  end

  test "account returns a fresh object for a duplicated user" do
    user = create(:user)
    copy = user.dup

    assert_not_same user.account, copy.account
    assert_same copy, copy.account.user
  end
end
