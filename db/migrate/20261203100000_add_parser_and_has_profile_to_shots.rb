class AddParserAndHasProfileToShots < ActiveRecord::Migration[8.1]
  def change
    add_column :shots, :parser, :string
    add_column :shots, :has_profile, :boolean, default: false, null: false
  end
end
