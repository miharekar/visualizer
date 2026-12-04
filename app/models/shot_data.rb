class ShotData
  prepend MemoWise
  include Profile

  def self.remote_service
    ActiveStorage::Blob.services.fetch(Rails.configuration.x.shot_data_service)
  end

  def self.remote_key(shot_id)
    "shots/#{shot_id}"
  end

  def self.download(shot_id)
    remote_service.download(remote_key(shot_id))
  end

  def self.build(shot, body)
    new(shot:, **JSON.parse(Zlib.gunzip(body)).symbolize_keys)
  end

  def self.delete(shot_id)
    remote_service.delete(remote_key(shot_id))
  end

  attr_accessor :shot
  attr_reader :data, :timeframe

  def initialize(shot: nil, data: nil, timeframe: nil, brewdata: nil, profile_fields: nil, extra: nil)
    @shot = shot
    @data = data
    @timeframe = timeframe
    @brewdata = brewdata
    @profile_fields = profile_fields
    @extra = extra
  end

  def upload
    self.class.remote_service.upload(self.class.remote_key(shot.id), StringIO.new(Zlib.gzip(JSON.generate(payload.as_json))), content_type: "application/gzip")
  end

  def extra
    @extra || {}
  end

  def profile_fields
    @profile_fields || {}
  end

  def brewdata
    @brewdata || {}
  end

  def chart_data?
    !beanconqueror?
  end

  %w[beanconqueror gaggiuino gaggimate].each do |parser|
    define_method(:"#{parser}?") do
      parser_name == parser
    end
  end

  def parser_name
    parser.split("::").last.downcase
  end

  def parser
    brewdata.fetch("parser", "Parsers::DecentTcl")
  end

  private

  def payload
    {data:, timeframe:, brewdata: @brewdata, profile_fields: @profile_fields, extra: @extra}
  end
end
