require "test_helper"

class CoffeeBags::ArchivesControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    host! "example.com"
    @user = create(:user, :premium)
    @roaster = create(:roaster, user: @user)
    @coffee_bag = create(:coffee_bag, roaster: @roaster, name: "Bourbon", roast_date: nil)
    sign_in(@user)
  end

  test "create archives the bag and redirects keeping filters" do
    post coffee_bag_archive_url(@coffee_bag, roaster: "Cat", coffee: "Bour")

    assert_redirected_to coffee_bags_url(roaster: "Cat", coffee: "Bour", format: :html)
    assert_equal "Bourbon was archived.", flash[:notice]
    assert @coffee_bag.reload.archived?
  end

  test "create via turbo stream replaces the card" do
    post coffee_bag_archive_url(@coffee_bag), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@coffee_bag)
    assert_select "turbo-stream[action=append][target=notifications-container]", count: 0
    assert_select "form[action=?]", coffee_bag_archive_path(@coffee_bag) do
      assert_select "input[name=_method][value=delete]"
    end
  end

  test "create refused for an archived bag alerts" do
    @coffee_bag.update!(archived_at: 1.day.ago)

    post coffee_bag_archive_url(@coffee_bag, coffee: "Bour")

    assert_redirected_to coffee_bags_url(coffee: "Bour", format: :html)
    assert_equal "Bourbon is already archived.", flash[:alert]
    assert_nil flash[:notice]
  end

  test "create refused via turbo stream appends an alert and shows current state" do
    @coffee_bag.update!(archived_at: 1.day.ago)

    post coffee_bag_archive_url(@coffee_bag), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@coffee_bag)
    assert_select "turbo-stream[action=append][target=notifications-container]", text: /Bourbon is already archived\./
    assert_select "form[action=?]", coffee_bag_archive_path(@coffee_bag) do
      assert_select "input[name=_method][value=delete]"
    end
  end

  test "destroy restores the bag" do
    @coffee_bag.update!(archived_at: 1.day.ago)

    delete coffee_bag_archive_url(@coffee_bag, roaster: "Cat")

    assert_redirected_to coffee_bags_url(roaster: "Cat", format: :html)
    assert_equal "Bourbon was restored.", flash[:notice]
    assert_not @coffee_bag.reload.archived?
  end

  test "destroy of a bag that isn't archived alerts" do
    delete coffee_bag_archive_url(@coffee_bag)

    assert_redirected_to coffee_bags_url(format: :html)
    assert_equal "Bourbon isn't archived.", flash[:alert]
    assert_nil flash[:notice]
  end

  test "destroy refused via turbo stream appends an alert and shows current state" do
    delete coffee_bag_archive_url(@coffee_bag), as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=?]", dom_id(@coffee_bag)
    assert_select "turbo-stream[action=append][target=notifications-container]", text: /Bourbon isn't archived\./
    assert_select "form[action=?]", coffee_bag_archive_path(@coffee_bag) do
      assert_select "input[name=_method]", count: 0
    end
  end
end
