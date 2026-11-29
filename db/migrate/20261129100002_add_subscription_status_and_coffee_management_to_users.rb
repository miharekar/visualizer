class AddSubscriptionStatusAndCoffeeManagementToUsers < ActiveRecord::Migration[8.1]
  def change
    create_enum :user_coffee_management, %w[off on suspended]
    add_column :users, :coffee_management, :enum, enum_type: :user_coffee_management, default: "off", null: false
    up_only { execute "UPDATE users SET coffee_management = 'on' WHERE coffee_management_enabled" }

    create_enum :user_subscription_status, %w[trialing active canceling past_due paused ended]
    add_column :users, :subscription_status, :enum, enum_type: :user_subscription_status
  end
end
