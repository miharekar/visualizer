class RemoveDisabledAtFromUsers < ActiveRecord::Migration[8.1]
  def change
    up_only do
      execute "UPDATE users SET account_status = 'active' WHERE account_status = 'unconfirmed' AND confirmed_at IS NOT NULL"
    end
    remove_column :users, :disabled_at, :datetime
  end
end
