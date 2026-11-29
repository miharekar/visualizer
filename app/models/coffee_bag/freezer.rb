class CoffeeBag::Freezer
  attr_reader :coffee_bag

  def initialize(coffee_bag)
    @coffee_bag = coffee_bag
  end

  def state
    if coffee_bag.frozen_date.blank?
      :fresh
    elsif coffee_bag.defrosted_date.blank?
      :frozen
    else
      :defrosted
    end
  end

  def can_put_in?
    state == :fresh && !coffee_bag.archived?
  end

  def can_take_out?
    state == :frozen
  end

  def put_in(on: Date.current)
    if can_put_in?
      coffee_bag.update(frozen_date: on)
    else
      refuse(put_in_refusal)
    end
  end

  def take_out(on: Date.current)
    if can_take_out?
      coffee_bag.update(defrosted_date: on)
    else
      refuse("#{coffee_bag.display_name} isn't in the freezer.")
    end
  end

  def days(up_to:)
    return if coffee_bag.frozen_date.blank? || up_to.blank?

    end_date = [coffee_bag.defrosted_date || up_to.to_date, up_to.to_date].min
    return if coffee_bag.frozen_date > end_date

    (end_date - coffee_bag.frozen_date).to_i
  end

  private

  def put_in_refusal
    if coffee_bag.archived?
      "Restore #{coffee_bag.display_name} before freezing it."
    elsif state == :frozen
      "#{coffee_bag.display_name} is already in the freezer."
    else
      "#{coffee_bag.display_name} was already defrosted. Edit its dates to freeze it again."
    end
  end

  def refuse(message)
    coffee_bag.errors.add(:base, message)
    false
  end
end
