class RemoveCoffeeManagementEnabledFromUsers < ActiveRecord::Migration[8.1]
  def change
    remove_column :users, :coffee_management_enabled, :boolean, default: false, null: false
  end
end
