class DropShotInformations < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    drop_table :shot_informations
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
