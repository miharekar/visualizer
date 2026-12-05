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
end
