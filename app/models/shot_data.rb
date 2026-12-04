class ShotData
  prepend MemoWise
  include ShotInformation::Profile
  include ShotInformation::ParserName

  def self.build(shot, body)
    new(shot:, **JSON.parse(Zlib.gunzip(body)).symbolize_keys)
  end

  attr_reader :shot, :data, :timeframe

  def initialize(shot:, data: nil, timeframe: nil, brewdata: nil, profile_fields: nil, extra: nil)
    @shot = shot
    @data = data
    @timeframe = timeframe
    @brewdata = brewdata
    @profile_fields = profile_fields
    @extra = extra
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
end
