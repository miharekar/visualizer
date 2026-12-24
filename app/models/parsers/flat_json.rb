module Parsers
  class FlatJson < Base
    DATA_LABELS = %w[pressure flow weight pressure_goal flow_goal temperature_basket temperature_mix temperature_goal].freeze

    def parse
      @start_time = Time.at(json["timestamp"].to_i).utc
      @timeframe = json["elapsed"]
      @profile_title = json["profile_title"]
      DATA_LABELS.each { |label| @data["espresso_#{label}"] = json[label] if json[label].is_a?(Array) }
      @extra = json.slice(*EXTRA_DATA_CAPTURE)
      @extra["my_name"] ||= json["barista"]
    end
  end
end
