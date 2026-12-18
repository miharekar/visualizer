class AddPublicCreatedAtIndexToShots < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    without_statement_timeout do
      add_index :shots, :created_at, where: "public", name: "index_shots_on_created_at_where_public", algorithm: :concurrently
    end
  end

  def down
    without_statement_timeout do
      remove_index :shots, name: "index_shots_on_created_at_where_public", algorithm: :concurrently
    end
  end

  private

  def without_statement_timeout
    previous_timeout = select_value("SHOW statement_timeout")
    execute "SET statement_timeout = 0"
    yield
  ensure
    execute "SET statement_timeout = #{connection.quote(previous_timeout)}" if previous_timeout
  end
end
