require "test_helper"

class CoffeeBags::FreezersControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    host! "example.com"
    @user = create(:user, :premium)
    @roaster = create(:roaster, user: @user)
    @coffee_bag = create(:coffee_bag, roaster: @roaster, name: "Bourbon", roast_date: nil)
    sign_in(@user)
  end

  test "create freezes the bag and redirects keeping filters" do
    post coffee_bag_freezer_url(@coffee_bag, roaster: "Cat", coffee: "Bour")

    assert_redirected_to coffee_bags_url(roaster: "Cat", coffee: "Bour", format: :html)
    assert_equal "Bourbon was frozen.", flash[:notice]
    assert_equal Date.current, @coffee_bag.reload.frozen_date
  end

  test "create via turbo stream replaces the card" do
    post coffee_bag_freezer_url(@coffee_bag), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@coffee_bag)
    assert_select "turbo-stream[action=append][target=notifications-container]", count: 0
    assert_select "form[action=?]", coffee_bag_freezer_path(@coffee_bag) do
      assert_select "input[name=_method][value=delete]"
    end
  end

  test "create refused for an archived bag alerts and keeps filters" do
    @coffee_bag.update!(archived_at: 1.day.ago)

    post coffee_bag_freezer_url(@coffee_bag, roaster: "Cat")

    assert_redirected_to coffee_bags_url(roaster: "Cat", format: :html)
    assert_equal "Restore Bourbon before freezing it.", flash[:alert]
    assert_nil flash[:notice]
    assert_nil @coffee_bag.reload.frozen_date
  end

  test "create refused via turbo stream appends an alert and shows current state" do
    @coffee_bag.update!(frozen_date: Date.new(2025, 1, 10))

    post coffee_bag_freezer_url(@coffee_bag), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@coffee_bag)
    assert_select "turbo-stream[action=append][target=notifications-container]", text: /Bourbon is already in the freezer\./
    assert_select "form[action=?]", coffee_bag_freezer_path(@coffee_bag)
  end

  test "destroy defrosts the bag" do
    @coffee_bag.update!(frozen_date: Date.new(2025, 1, 10))

    delete coffee_bag_freezer_url(@coffee_bag, coffee: "Bour")

    assert_redirected_to coffee_bags_url(coffee: "Bour", format: :html)
    assert_equal "Bourbon was defrosted.", flash[:notice]
    assert_equal Date.current, @coffee_bag.reload.defrosted_date
  end

  test "destroy of a bag that was never frozen reports failure" do
    delete coffee_bag_freezer_url(@coffee_bag)

    assert_redirected_to coffee_bags_url(format: :html)
    assert_equal "Bourbon isn't in the freezer.", flash[:alert]
    assert_nil flash[:notice]
    assert_nil @coffee_bag.reload.defrosted_date
  end

  test "destroy refused via turbo stream appends an alert and shows current state" do
    delete coffee_bag_freezer_url(@coffee_bag), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@coffee_bag)
    assert_select "turbo-stream[action=append][target=notifications-container]", text: /Bourbon isn't in the freezer\./
    assert_select "form[action=?]", coffee_bag_freezer_path(@coffee_bag) do
      assert_select "input[name=_method]", count: 0
    end
  end

  test "destroy failing validation via turbo stream shows the persisted state, not the rejected dates" do
    @coffee_bag.update!(frozen_date: Date.current + 3.days)

    delete coffee_bag_freezer_url(@coffee_bag), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=append][target=notifications-container]", text: /Defrosted date must be after frozen date/
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@coffee_bag) do
      assert_select "form[action=?] input[name=_method][value=delete]", coffee_bag_freezer_path(@coffee_bag)
      assert_select "td", text: "Defrosted on", count: 0
    end
    assert_nil @coffee_bag.reload.defrosted_date
  end

  test "another user's bag is not found" do
    other = create(:coffee_bag, roaster: create(:roaster, user: create(:user, :premium)))

    post coffee_bag_freezer_url(other)

    assert_redirected_to coffee_bags_url
    assert_equal "Coffee bag not found", flash[:alert]
    assert_nil other.reload.frozen_date
  end

  test "non premium users are refused" do
    sign_in(create(:user))

    post coffee_bag_freezer_url(@coffee_bag)

    assert_nil @coffee_bag.reload.frozen_date
  end
end
