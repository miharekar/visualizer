module Parsers
  class Beanconqueror < Base
    CUSTOM_FLOW_KEYS = %w[customMetrics customAxes].freeze

    def parse
      @start_time = Time.at(json.dig("brew", "config", "unix_timestamp").to_i).utc
      @profile_title = json.dig("preparation", "name").presence || "Beanconqueror"
      @brewdata = json
      set_extra
      set_drink_weight
      fake_timeframe
    end

    private

    memo_wise def sha
      Digest::SHA256.base64digest(brewdata["brewFlow"].sort.to_json) if brewdata["brewFlow"].present?
    end

    def existing_shot(user)
      if json["visualizerId"].present?
        Shot.find_by(id: json["visualizerId"], user:)
      elsif json.dig("meta", "visualizer", "shot_id").present?
        Shot.find_by(id: json.dig("meta", "visualizer", "shot_id"), user:)
      end
    end

    def set_coffee_bag_attributes(shot)
      bean_information = brewdata.dig("bean", "bean_information")&.first
      attributes = {
        country: bean_information&.dig("country"),
        region: bean_information&.dig("region"),
        farm: bean_information&.dig("farm"),
        farmer: bean_information&.dig("farmer"),
        variety: bean_information&.dig("variety"),
        elevation: bean_information&.dig("elevation"),
        processing: bean_information&.dig("processing"),
        harvest_time: bean_information&.dig("harvest_time"),
        quality_score: brewdata.dig("bean", "cupping_points"),
        tasting_notes: brewdata.dig("bean", "aromatics")
      }
      shot.coffee_bag.update(attributes)
    end

    def set_extra
      @extra["bean_brand"] = brewdata.dig("bean", "roaster")
      @extra["bean_type"] = brewdata.dig("bean", "name")
      @extra["roast_level"] = brewdata.dig("bean", "roast")
      @extra["roast_date"] = brewdata.dig("bean", "roastingDate")
      @extra["grinder_model"] = brewdata.dig("mill", "name")
      @extra["grinder_setting"] = brewdata.dig("brew", "grind_size")
      @extra["bean_weight"] = brewdata.dig("brew", "grind_weight")
      @extra["drink_tds"] = brewdata.dig("brew", "tds")
      @extra["drink_ey"] = brewdata.dig("brew", "ey")
    end

    def set_drink_weight
      weight = brewdata.dig("brew", "brew_beverage_quantity")
      @extra["drink_weight"] = weight.to_f.nonzero? ? weight : brewdata.dig("brew", "brew_quantity")
    end

    def fake_timeframe
      @timeframe = [extremes.map(&:last).max - extremes.map(&:first).min]
    end

    memo_wise def extremes
      brewdata["brewFlow"].except(*CUSTOM_FLOW_KEYS).filter_map do |_, values|
        next if values.blank?

        [values.first, values.last].map { Time.strptime(it["timestamp"], "%H:%M:%S.%L") }
      end
    end
  end
end
