class AllowPersonalAccessTokens < ActiveRecord::Migration[8.1]
  def change
    change_column_null :oauth_access_tokens, :application_id, true
    add_column :oauth_access_tokens, :name, :string
  end
end
