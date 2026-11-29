class TransitionValidator < ActiveModel::EachValidator
  def validate_each(record, attribute, value)
    from = record.attribute_in_database(attribute)
    record.errors.add(attribute, "can't change from #{from} to #{value}") if record.persisted? && from != value && options[:allowed].fetch(from, []).exclude?(value)
  end
end
