class AddAccountStatusToUsers < ActiveRecord::Migration[8.1]
  def change
    create_enum :user_account_status, %w[unconfirmed active disabled]
    add_column :users, :account_status, :enum, enum_type: :user_account_status, default: "unconfirmed", null: false
    up_only do
      execute "UPDATE users SET account_status = 'active' WHERE confirmed_at IS NOT NULL"
      execute "UPDATE users SET account_status = 'disabled' WHERE disabled_at IS NOT NULL AND confirmed_at IS NOT NULL"
    end
  end
end
