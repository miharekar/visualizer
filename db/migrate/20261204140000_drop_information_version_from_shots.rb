class DropInformationVersionFromShots < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    remove_column :shots, :information_version, :string
  end

  def down
    execute "SET LOCAL lock_timeout = '5s'"
    add_column :shots, :information_version, :string
  end
end
