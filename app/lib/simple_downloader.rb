class SimpleDownloader
  prepend MemoWise

  attr_reader :uri, :request, :http

  def initialize(url, headers: {})
    @uri = URI(url)
    @request = Net::HTTP::Get.new(uri)
    headers.each { |key, value| @request[key] = value }
    @http = Net::HTTP.new(uri.host, uri.port)
    @http.use_ssl = true
    @http.open_timeout = 10
    @http.read_timeout = 30
  end

  memo_wise def response
    http.request(request)
  end

  def body
    response.body if response.is_a?(Net::HTTPSuccess)
  end
end
