class AddPublicStartTimeIndexToShots < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    execute "SET statement_timeout = 0"
    add_index :shots, %i[start_time id], order: {start_time: :desc, id: :desc}, where: "public", name: "index_shots_on_start_time_and_id_where_public", algorithm: :concurrently
  end

  def down
    remove_index :shots, name: "index_shots_on_start_time_and_id_where_public", algorithm: :concurrently
  end
end
