require "test_helper"

class HomeControllerTest < ActionDispatch::IntegrationTest
  test "show renders without updates" do
    Update.delete_all

    get root_url

    assert_response :success
    assert_not_includes response.body, "Latest Updates"
  end

  test "show directs JSON requests to the API documentation" do
    get root_url, headers: {"Accept" => "application/json"}

    assert_response :not_acceptable
    assert_equal "application/json", response.media_type
    assert_equal({
      "error" => "This is not an API endpoint.",
      "api_docs" => "https://apidocs.visualizer.coffee"
    }, response.parsed_body)
  end

  test "show renders HTML for any Accept header" do
    get root_url, headers: {"Accept" => "*/*"}

    assert_response :success
    assert_equal "text/html", response.media_type
  end
end
