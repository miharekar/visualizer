require "resolv"

class CoffeeBagScraper
  BLOCK_PATTERNS = [
    /your access to this site has been limited/i,
    /access from your area has been temporarily limited/i
  ].freeze
  BLOCKED_RESPONSE_CLASSES = [Net::HTTPTooManyRequests].freeze
  STEPS = {
    "starting" => {label: "Starting", progress: 10},
    "fetching" => {label: "Fetching page", progress: 35},
    "retrying" => {label: "Retrying in browser mode", progress: 50},
    "extracting" => {label: "AI extraction", progress: 75},
    "finalizing" => {label: "Applying", progress: 90}
  }.freeze

  attr_reader :user, :url, :request_id

  def initialize(user, url, request_id)
    @user = user
    @url = url
    @request_id = request_id
  end

  def scrape
    run_step("fetching") { page_content(url) }
      .then { |content| run_step("extracting") { OpenAi.new.message(content) } }
      .then { |response| run_step("finalizing") { JSON.parse(response).compact_blank } }
  end

  private

  def run_step(status)
    STEPS.fetch(status)
    CoffeeBagScraperChannel.broadcast_to(user, {request_id:, status:})
    yield
  end

  def page_content(url, limit = 5)
    raise ArgumentError, "Too many HTTP redirects" if limit.zero?

    uri = URI.parse(url)
    raise ArgumentError, "URL must be an HTTP or HTTPS URL" unless uri.is_a?(URI::HTTP) && uri.host.present?

    response = get_response(uri)
    if response.nil? || is_blocked?(response)
      crawlbase_content(url)
    elsif response.is_a?(Net::HTTPRedirection)
      redirected_url = URI.join(url, response["location"]).to_s
      page_content(redirected_url, limit - 1)
    else
      content = extract_content(response)
      content.size < 100 ? crawlbase_content(url) : content
    end
  end

  def get_response(uri)
    addresses = Resolv.getaddresses(uri.host)
    raise ArgumentError, "URL must resolve to a public IP address" if addresses.empty? || addresses.any? { private_address?(it) }

    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", ipaddr: addresses.first, open_timeout: 10) do |http|
      http.get(uri.request_uri)
    end
  rescue Net::OpenTimeout
    nil
  end

  def private_address?(address)
    ip = IPAddr.new(address)
    ip.private? || ip.loopback? || ip.link_local? || ip.multicast? || ip.to_i.zero?
  end

  def crawlbase_content(url)
    run_step("retrying") do
      response = SimpleDownloader.new("https://api.crawlbase.com/?token=#{Rails.application.credentials.crawlbase.token}&url=#{CGI.escape(url)}").response
      extract_content(response)
    end
  end

  def extract_content(response)
    if response.is_a?(Net::HTTPSuccess)
      doc = Nokogiri::HTML(response.body)
      doc.search("script, style, svg, img").remove
      doc.text.squish
    else
      raise "Failed to fetch page: #{response.code} #{response.message}"
    end
  end

  def is_blocked?(response)
    body = response.body.to_s
    BLOCKED_RESPONSE_CLASSES.any? { |response_class| response.is_a?(response_class) } ||
      BLOCK_PATTERNS.any? { |pattern| body.match?(pattern) }
  end
end
