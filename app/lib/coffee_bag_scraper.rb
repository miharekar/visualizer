require "resolv"

class CoffeeBagScraper
  class InvalidPage < ArgumentError; end

  ALLOWED_PORTS = [80, 443].freeze
  MAX_RESPONSE_BYTES = 2.megabytes
  MAX_CONTENT_LENGTH = 50_000
  NON_GLOBAL_RANGES = %w[
    0.0.0.0/8
    100.64.0.0/10
    192.0.0.0/24
    192.0.2.0/24
    198.18.0.0/15
    198.51.100.0/24
    203.0.113.0/24
    240.0.0.0/4
    ::ffff:0:0:0/96
    64:ff9b::/96
    2001:db8::/32
    2002::/16
  ].map { IPAddr.new(it) }.freeze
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
    raise InvalidPage, "Too many HTTP redirects" if limit.zero?

    uri = URI.parse(url)
    raise InvalidPage, "URL must be an HTTP or HTTPS URL" unless uri.is_a?(URI::HTTP) && uri.host.present? && ALLOWED_PORTS.include?(uri.port)

    response, body = get_response(uri)
    if response.nil? || is_blocked?(response, body)
      crawlbase_content(url)
    elsif response.is_a?(Net::HTTPRedirection)
      redirected_url = URI.join(url, response["location"]).to_s
      page_content(redirected_url, limit - 1)
    else
      content = extract_content(response, body)
      content.size < 100 ? crawlbase_content(url) : content
    end
  end

  def get_response(uri)
    addresses = Resolv.getaddresses(uri.host)
    raise InvalidPage, "URL must resolve to a public IP address" if addresses.empty? || addresses.any? { private_address?(it) }

    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", ipaddr: addresses.first, open_timeout: 10, read_timeout: 10) do |http|
      http.request_get(uri.request_uri) do |response|
        return [response, ""] if response.is_a?(Net::HTTPRedirection)

        body = +""
        response.read_body do |chunk|
          body << chunk
          raise InvalidPage, "Page is too large to scrape" if body.bytesize > MAX_RESPONSE_BYTES
        end
        return [response, body]
      end
    end
  rescue Net::OpenTimeout, Errno::ENETUNREACH
    nil
  end

  def private_address?(address)
    ip = IPAddr.new(address)
    ip = ip.native if ip.ipv4_mapped?
    ip.private? || ip.loopback? || ip.link_local? || ip.multicast? || ip.to_i.zero? || NON_GLOBAL_RANGES.any? { it.include?(ip) }
  end

  def crawlbase_content(url)
    run_step("retrying") do
      retried = false
      begin
        response = SimpleDownloader.new("https://api.crawlbase.com/?token=#{Rails.application.credentials.crawlbase.token}&url=#{CGI.escape(url)}").response
      rescue Net::OpenTimeout, Errno::ENETUNREACH
        raise if retried

        retried = true
        retry
      end
      extract_content(response, response.body.to_s)
    end
  end

  def extract_content(response, body)
    if response.is_a?(Net::HTTPSuccess)
      doc = Nokogiri::HTML(body.byteslice(0, MAX_RESPONSE_BYTES))
      doc.search("script, style, svg, img").remove
      doc.text.squish.first(MAX_CONTENT_LENGTH)
    else
      raise "Failed to fetch page: #{response.code} #{response.message}"
    end
  end

  def is_blocked?(response, body)
    BLOCKED_RESPONSE_CLASSES.any? { |response_class| response.is_a?(response_class) } ||
      BLOCK_PATTERNS.any? { |pattern| body.to_s.match?(pattern) }
  end
end
