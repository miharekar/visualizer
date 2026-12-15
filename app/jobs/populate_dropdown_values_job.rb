class PopulateDropdownValuesJob < ApplicationJob
  queue_as :low

  def perform(user: nil, values: nil)
    if user && values
      insert_values(user, values)
    elsif user
      populate_dropdown_values(user)
    else
      User.find_each { |user| populate_dropdown_values(user) }
    end
  end

  private

  def populate_dropdown_values(user)
    values = DropdownValue::VALID_KINDS.index_with do |kind|
      user.shots.distinct.pluck(kind).compact_blank - DropdownValue.where(user:, kind:).pluck(:value)
    end

    insert_values(user, values)
  end

  def insert_values(user, values)
    created_at = updated_at = Time.current
    rows = values.flat_map { |kind, kind_values| Array(kind_values).map { |value| {user_id: user.id, kind:, value:, created_at:, updated_at:} } }

    DropdownValue.insert_all(rows, unique_by: %i[user_id kind value]) if rows.any? # rubocop:disable Rails/SkipsModelValidations
  end
end
