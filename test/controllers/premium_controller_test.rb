require "test_helper"

class PremiumControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! "example.com"
  end

  test "index directs JSON requests to the API documentation" do
    get premium_index_url(format: :json)

    assert_response :not_acceptable
    assert_equal "application/json", response.media_type
    assert_equal({
      "error" => "This is not an API endpoint.",
      "api_docs" => "https://apidocs.visualizer.coffee"
    }, response.parsed_body)
  end

  test "index compares free and premium limits" do
    get premium_index_url

    assert_select "#limits tbody tr" do |rows|
      assert_equal [
        ["10", "Unlimited"], ["1 month", "All time"], ["2 weeks", "All time"],
        ["10", "100"], ["50", "500"], ["200", "Unlimited"], ["1 active", "Unlimited"], ["—", "Included"]
      ], rows.map { |row| row.css("td").map(&:text) }
    end
  end

  test "create redirects subscribers with a future expiry to manage" do
    user = create(:user, premium_expires_at: 1.week.from_now)
    sign_in(user)

    post premium_index_url

    assert_redirected_to manage_premium_index_url
  end

  test "create uses the trial product only when the user is trial eligible" do
    with_credentials(creem: {api_key: "key", product_id: "paid", product_id_trial: "trial"}) do
      checkouts = []
      stub_request(:post, "https://test-api.creem.io/v1/checkouts").to_return do |request|
        checkouts << JSON.parse(request.body)["product_id"]
        {status: 200, body: {"checkout_url" => "https://checkout.example/x"}.to_json}
      end

      sign_in(create(:user))
      post premium_index_url
      sign_in(create(:user, premium_expires_at: 1.year.ago))
      post premium_index_url

      assert_equal %w[trial paid], checkouts
    end
  end

  test "index renders HTML with wildcard accept" do
    get premium_index_url, headers: {"Accept" => "*/*"}

    assert_response :success
    assert_equal "text/html", response.media_type
    assert_includes response.body, "Access your complete shot history"
  end
end
