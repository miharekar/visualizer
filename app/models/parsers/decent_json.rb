module Parsers
  class DecentJson < Base
    JSON_MAPPING = {"_weight" => "by_weight", "_weight_raw" => "by_weight_raw", "_goal" => "goal"}.freeze

    def parse
      @start_time = Time.at(json["timestamp"].to_i).utc
      @timeframe = json["elapsed"]
      @profile_fields["json"] = json["profile"]
      @profile_title = json.dig("profile", "title")

      %w[pressure flow].each do |key|
        @data["espresso_#{key}"] = json.dig(key, key)

        JSON_MAPPING.each do |suffix, subkey|
          value = json.dig(key, subkey)
          next if value.blank?

          @data["espresso_#{key}#{suffix}"] = value
        end
      end

      json["temperature"].to_h.slice(*%w[basket mix goal mix_goal]).compact.each do |key, value|
        @data["espresso_temperature_#{key}"] = value
      end

      %w[weight water_dispensed].each do |key|
        @data["espresso_#{key}"] = json.dig("totals", key)
      end

      @data["espresso_state_change"] = json["state_change"]

      settings = app_settings
      EXTRA_DATA_CAPTURE.each do |key|
        @extra[key] = settings[key]
      end

      PROFILE_FIELDS.each do |key|
        @profile_fields[key] = settings[key]
      end
    end

    private

    def app_settings
      data = json["app"]["data"] if json["app"].is_a?(Hash)
      settings = data["settings"] if data.is_a?(Hash)
      settings.is_a?(Hash) ? settings : {}
    end
  end
end
