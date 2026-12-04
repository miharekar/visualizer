class RemoveShotInformationsForeignKey < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    remove_foreign_key :shot_informations, :shots
  end

  def down
    add_foreign_key :shot_informations, :shots, validate: false
  end
end
