require "test_helper"

class CoffeeBag::FreezerTest < ActiveSupport::TestCase
  setup do
    user = create(:user, :with_coffee_management)
    @roaster = create(:roaster, user:)
  end

  test "state is derived from the dates" do
    assert_equal :fresh, build_bag.freezer.state
    assert_equal :frozen, build_bag(frozen_date: Date.new(2025, 1, 10)).freezer.state
    assert_equal :defrosted, build_bag(frozen_date: Date.new(2025, 1, 10), defrosted_date: Date.new(2025, 1, 12)).freezer.state
  end

  test "put_in freezes a fresh bag" do
    coffee_bag = create_bag

    assert coffee_bag.freezer.put_in(on: Date.new(2025, 1, 10))
    assert_equal Date.new(2025, 1, 10), coffee_bag.reload.frozen_date
    assert coffee_bag.in_freezer?
  end

  test "put_in refuses an archived bag" do
    coffee_bag = create_bag(archived_at: 1.day.ago)

    assert_not coffee_bag.freezer.can_put_in?
    assert_not coffee_bag.freezer.put_in
    assert_equal ["Restore Bourbon before freezing it."], coffee_bag.errors[:base]
    assert_nil coffee_bag.reload.frozen_date
  end

  test "put_in refuses a bag already in the freezer" do
    coffee_bag = create_bag(frozen_date: Date.new(2025, 1, 10))

    assert_not coffee_bag.freezer.put_in
    assert_equal ["Bourbon is already in the freezer."], coffee_bag.errors[:base]
  end

  test "put_in refuses a defrosted bag" do
    coffee_bag = create_bag(frozen_date: Date.new(2025, 1, 10), defrosted_date: Date.new(2025, 1, 12))

    assert_not coffee_bag.freezer.put_in
    assert_equal ["Bourbon was already defrosted. Edit its dates to freeze it again."], coffee_bag.errors[:base]
    assert_equal Date.new(2025, 1, 10), coffee_bag.reload.frozen_date
  end

  test "take_out defrosts a frozen bag" do
    coffee_bag = create_bag(frozen_date: Date.new(2025, 1, 10))

    assert coffee_bag.freezer.can_take_out?
    assert coffee_bag.freezer.take_out(on: Date.new(2025, 1, 12))
    assert_equal Date.new(2025, 1, 12), coffee_bag.reload.defrosted_date
    assert_not coffee_bag.in_freezer?
  end

  test "take_out refuses a bag that isn't in the freezer" do
    coffee_bag = create_bag

    assert_not coffee_bag.freezer.can_take_out?
    assert_not coffee_bag.freezer.take_out
    assert_equal ["Bourbon isn't in the freezer."], coffee_bag.errors[:base]
    assert_nil coffee_bag.reload.defrosted_date
  end

  test "take_out refuses a date before the frozen date" do
    coffee_bag = create_bag(frozen_date: Date.new(2025, 1, 10))

    assert_not coffee_bag.freezer.take_out(on: Date.new(2025, 1, 9))
    assert_includes coffee_bag.errors[:defrosted_date], "must be after frozen date"
  end

  test "days returns nil when never frozen" do
    assert_nil build_bag.freezer.days(up_to: Date.new(2025, 1, 9))
  end

  test "days returns nil when shot date is before frozen date" do
    assert_nil build_bag(frozen_date: Date.new(2025, 1, 10)).freezer.days(up_to: Date.new(2025, 1, 9))
  end

  test "days uses shot date when bag is still frozen" do
    assert_equal 5, build_bag(frozen_date: Date.new(2025, 1, 10)).freezer.days(up_to: Date.new(2025, 1, 15))
  end

  test "days uses defrosted date when it is before shot date" do
    coffee_bag = build_bag(frozen_date: Date.new(2025, 1, 10), defrosted_date: Date.new(2025, 1, 12))

    assert_equal 2, coffee_bag.freezer.days(up_to: Date.new(2025, 1, 15))
  end

  private

  def build_bag(**attributes)
    build(:coffee_bag, roaster: @roaster, name: "Bourbon", roast_date: nil, **attributes)
  end

  def create_bag(**attributes)
    create(:coffee_bag, roaster: @roaster, name: "Bourbon", roast_date: nil, **attributes)
  end
end
