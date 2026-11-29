class User::Account
  CONFIRMATION_WINDOW = 7.days
  TRANSITIONS = {
    "unconfirmed" => %w[active disabled],
    "active" => %w[disabled],
    "disabled" => %w[active]
  }.freeze

  attr_reader :user

  def initialize(user)
    @user = user
  end

  def confirm
    if user.unconfirmed?
      user.update!(account_status: "active", confirmed_at: Time.current)
    else
      user.active?
    end
  end

  def disable
    user.update!(account_status: "disabled")
  end

  def enable
    user.update!(account_status: "active")
  end
end
