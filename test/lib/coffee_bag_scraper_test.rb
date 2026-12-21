require "test_helper"

class CoffeeBagScraperTest < ActiveSupport::TestCase
  test "identifies multicast addresses" do
    assert IPAddr.new("224.0.0.1").multicast?
    assert IPAddr.new("ff00::1").multicast?
    assert_not IPAddr.new("8.8.8.8").multicast?
  end

  test "rejects private and non-global addresses" do
    scraper = CoffeeBagScraper.new(create(:user), "http://127.0.0.1", "request-id")

    %w[127.0.0.1 0.0.0.1 100.64.0.1 198.18.0.1 240.0.0.1].each do |host|
      error = assert_raises(ArgumentError) { scraper.__send__(:page_content, "http://#{host}") }
      assert_equal "URL must resolve to a public IP address", error.message
    end

    %w[::ffff:100.64.0.1 64:ff9b::127.0.0.1 ::ffff:0:127.0.0.1 2002:7f00:0001::].each do |address|
      assert scraper.__send__(:private_address?, address), "expected #{address} to be blocked"
    end
  end

  test "the job explains a rejected URL to the user" do
    user = create(:user)
    assert_broadcast_on(CoffeeBagScraperChannel.broadcasting_for(user), {request_id: "request-id", error: "URL must resolve to a public IP address"}) do
      CoffeeBagScrapeJob.perform_now(user, "http://127.0.0.1", "request-id")
    end
  end

  test "retries a failed Crawlbase connection once" do
    scraper = CoffeeBagScraper.new(create(:user), "https://93.184.216.34", "request-id")
    stub = stub_request(:get, %r{https://api\.crawlbase\.com/}).to_timeout.then.to_return(body: "<p>Beans</p>")
    with_credentials(crawlbase: {token: "test"}) do
      assert_equal "Beans", scraper.__send__(:crawlbase_content, scraper.url)
    end
    assert_requested stub, times: 2
  end

  test "rejects non-standard ports" do
    scraper = CoffeeBagScraper.new(create(:user), "https://93.184.216.34:8443", "request-id")

    assert_raises(ArgumentError) { scraper.__send__(:page_content, "https://93.184.216.34:8443") }
  end

  test "rejects oversized responses" do
    scraper = CoffeeBagScraper.new(create(:user), "https://93.184.216.34", "request-id")
    stub_request(:get, "https://93.184.216.34/").to_return(status: 200, body: "a" * (CoffeeBagScraper::MAX_RESPONSE_BYTES + 1))

    error = assert_raises(ArgumentError) { scraper.__send__(:page_content, "https://93.184.216.34") }
    assert_equal "Page is too large to scrape", error.message
  end

  test "rejects redirects to private addresses" do
    scraper = CoffeeBagScraper.new(create(:user), "https://93.184.216.34", "request-id")
    stub_request(:get, "https://93.184.216.34/").to_return(status: 302, headers: {"Location" => "http://127.0.0.1/secret"})

    assert_raises(ArgumentError) { scraper.__send__(:page_content, "https://93.184.216.34") }
  end

  test "falls back to crawlbase when connection times out" do
    scraper = CoffeeBagScraper.new(create(:user), "https://93.184.216.34", "request-id")
    stub_request(:get, "https://93.184.216.34/").to_timeout
    scraper.define_singleton_method(:crawlbase_content) { |_url| "crawlbase content" }

    assert_equal "crawlbase content", scraper.__send__(:page_content, "https://93.184.216.34")
  end

  test "run_step raises KeyError for an unknown step" do
    scraper = CoffeeBagScraper.new(create(:user), "https://93.184.216.34", "request-id")

    assert_raises(KeyError) { scraper.__send__(:run_step, "bogus") { flunk } }
  end

  test "run_step broadcasts a known step" do
    user = create(:user)
    scraper = CoffeeBagScraper.new(user, "https://93.184.216.34", "request-id")

    assert_broadcast_on(CoffeeBagScraperChannel.broadcasting_for(user), {request_id: "request-id", status: "fetching"}) do
      assert_equal :done, scraper.__send__(:run_step, "fetching") { :done }
    end
  end
end
