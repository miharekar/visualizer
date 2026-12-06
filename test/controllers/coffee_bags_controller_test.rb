require "test_helper"

class CoffeeBagsControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! "example.com"
    @user = create(:user, :premium)
    @roaster = create(:roaster, user: @user)
    @coffee_bag = create(:coffee_bag, roaster: @roaster, notes: "<p><strong>Before</strong></p>")
    sign_in(@user)
  end

  test "rich notes use Lexxy and persist HTML" do
    get edit_coffee_bag_url(@coffee_bag)

    assert_response :success
    assert_select "lexxy-editor[name='coffee_bag[notes]']"
    assert_includes response.body, "&lt;strong&gt;Before&lt;/strong&gt;"

    patch coffee_bag_url(@coffee_bag), params: {coffee_bag: {name: @coffee_bag.name, roaster_id: @roaster.id, notes: "<p><strong>Chocolate</strong></p>"}}

    assert_redirected_to coffee_bags_url(format: :html)
    assert_equal "<p><strong>Chocolate</strong></p>", @coffee_bag.reload.rich_text_html(:notes)
  end

  test "new form renders the scraper steps from CoffeeBagScraper::STEPS" do
    get new_coffee_bag_url

    assert_response :success
    assert_equal CoffeeBagScraper::STEPS.keys, css_select("li[data-step]").pluck("data-step")
    assert_equal CoffeeBagScraper::STEPS.values.map { it[:progress].to_s }, css_select("li[data-step]").pluck("data-progress")
    assert_equal CoffeeBagScraper::STEPS.values.pluck(:label), css_select("li[data-step]").map { it.text }
    assert_select "li[data-step=retrying].hidden", count: 1
    assert_select "li[data-step=starting]:not(.text-center):not(.text-right):not(.hidden)"
    assert_select "li[data-step=finalizing].text-right"
  end

  test "scrape info rejects malformed URLs and non-standard ports" do
    ["-lerida?srsltid=tracking", "https://example.coffee:8443/bag"].each do |url|
      assert_no_enqueued_jobs do
        post scrape_info_coffee_bags_url, params: {url:, request_id: "request-id"}, as: :json
      end

      assert_response :unprocessable_content
      assert_equal({"error" => "Please provide a valid HTTP or HTTPS URL."}, response.parsed_body)
    end
  end

  test "scrape info enqueues valid URLs" do
    assert_enqueued_with(job: CoffeeBagScrapeJob, args: [@user, "https://example.coffee/bag", "request-id"]) do
      post scrape_info_coffee_bags_url, params: {url: " https://example.coffee/bag ", request_id: "request-id"}, as: :json
    end

    assert_response :accepted
    assert_equal({"request_id" => "request-id"}, response.parsed_body)
  end

  test "index invites a premium user without bags to stock the shelf" do
    user = create(:user, :premium)
    sign_in(user)

    get coffee_bags_url

    assert_response :success
    assert_select "h2", text: /Stock your\s+shelf/
    assert_select "a[href='#{new_roaster_path}']", text: /Add a roaster/
  end

  test "index leaves out the roaster step for a user who already has a roaster" do
    user = create(:user, :premium)
    roaster = create(:roaster, user:)
    sign_in(user)

    get coffee_bags_url(roaster_id: roaster.id)

    assert_response :success
    assert_select "h2", text: /Stock your\s+shelf/
    assert_select "a", text: /Add a roaster/, count: 0
    assert_select "a[href='#{new_coffee_bag_path(roaster_id: roaster.id)}']", text: /Add a coffee bag/
  end

  test "index keeps the small empty block when the roaster filter matches no bags" do
    empty_roaster = create(:roaster, user: @user, name: "Empty")

    get coffee_bags_url(roaster_id: empty_roaster.id)

    assert_response :success
    assert_includes response.body, "No coffee bags yet"
    assert_select "h2", text: /Stock your\s+shelf/, count: 0
  end
end
