class ShotChart
  class ParsedShot
    class NoData < StandardError; end

    prepend MemoWise
    include Bsearch

    DATA_LABELS_MAP = {"weight" => "espresso_weight", "waterFlow" => "espresso_flow", "waterDispensedFlowSecond" => "espresso_flow", "realtimeFlow" => "espresso_flow_weight", "pressureFlow" => "espresso_pressure", "temperatureFlow" => "espresso_temperature_mix", "waterDispensed" => "espresso_water_dispensed"}.freeze
    DATA_VALUES_MAP = {"weight" => "actual_weight", "waterFlow" => "value", "waterDispensedFlowSecond" => "actual", "realtimeFlow" => "flow_value", "pressureFlow" => "actual_pressure", "temperatureFlow" => "actual_temperature", "waterDispensed" => "actual"}.freeze
    TIMESTAMP = /\A([01]\d|2[0-3]):[0-5]\d:[0-5]\d\.\d{3}\z/
    STAGE_GOAL_LABELS = %w[espresso_pressure_goal espresso_flow_goal espresso_temperature_goal].freeze

    attr_reader :shot, :timeframe, :data

    def initialize(shot)
      @shot = shot
      @timeframe = []
      @data = {}

      if shot.shot_data&.chart_data?
        @timeframe = shot.shot_data.timeframe || []
        @data = shot.shot_data.data || {}
      else
        parse_brew_flow
      end
      raise NoData unless has_data?
    end

    memo_wise def fahrenheit?
      shot.shot_data.extra["enable_fahrenheit"].to_i == 1
    end

    memo_wise def stage_indices
      has_state_data = data.key?("espresso_state_change") && data["espresso_state_change"].present?
      has_state_data ? stages_from_state_change : detect_stages_from_data
    end

    def has_data?
      timeframe.size > 1 && data.values.any? { |series| series.respond_to?(:size) && series.size > 1 }
    end

    private

    def parse_brew_flow
      brew_flow = shot.shot_data&.brewdata.try(:[], "brewFlow")&.except(*Parsers::Beanconqueror::CUSTOM_FLOW_KEYS)
      return if brew_flow.blank?

      @timeframe = []
      relevant_keys = brew_flow.keys.select { |k| brew_flow[k].size > 1 } & DATA_LABELS_MAP.keys
      relevant_keys -= ["waterFlow"] if relevant_keys.include?("waterDispensedFlowSecond")
      @data = DATA_LABELS_MAP.values_at(*relevant_keys).index_with { [] }
      midnight = todays_midnight_epoch
      brew_flow.each_value do |data|
        data.each do |d|
          d["unix_timestamp"] = timestamp_to_f(d["timestamp"], midnight)
        end
      end
      longest = brew_flow.keys.max_by { |l| brew_flow[l].size }
      start = brew_flow[longest].first["unix_timestamp"].to_f
      brew_flow[longest].each do |d|
        @timeframe << (d["unix_timestamp"] - start).round(4).to_s
        relevant_keys.each do |key|
          closest = closest_bsearch(brew_flow[key], d["unix_timestamp"], key: "unix_timestamp")
          value = closest[DATA_VALUES_MAP[key]]
          value /= 10.0 if key == "waterDispensed" && value
          @data[DATA_LABELS_MAP[key]] << (value&.positive? ? value : 0)
        end
      end
    end

    def timestamp_to_f(timestamp, midnight)
      if midnight && timestamp.is_a?(String) && TIMESTAMP.match?(timestamp)
        seconds = midnight + (timestamp[0, 2].to_i * 3600) + (timestamp[3, 2].to_i * 60) + timestamp[6, 2].to_i
        ((seconds * 1_000_000_000) + (timestamp[9, 3].to_i * 1_000_000)).to_f / 1e9
      else
        Time.strptime(timestamp, "%H:%M:%S.%L").to_f
      end
    end

    def todays_midnight_epoch
      now = Time.now.getlocal
      midnight = Time.local(now.year, now.mon, now.day).to_i
      tomorrow = now.to_date.next_day
      midnight if Time.local(tomorrow.year, tomorrow.mon, tomorrow.day).to_i == midnight + 86_400
    end

    def stages_from_state_change
      indices = []
      state_data = data["espresso_state_change"]
      current = state_data.find { |s| state_present?(s) }
      state_data.each.with_index do |s, i|
        next unless state_present?(s)
        next if s == current

        indices << i
        current = s
      end
      indices
    end

    def state_present?(state)
      return false if state.blank?

      state.is_a?(String) || !state.to_i.zero?
    end

    def detect_stages_from_data
      diffs = data.slice(*STAGE_GOAL_LABELS).values.compact_blank.flat_map do |d|
        d = d.map(&:to_f)
        (5...d.size).map { |i| [i, ((d[i] - d[i - 1]) - (d[i - 1] - d[i - 2])).abs] }
      end
      steps = (1..10_000).bsearch { |n| diffs.count { |_, diff| diff > n * 0.05 } <= shot.duration / 2 } || 10_000
      indices = diffs.filter_map { |i, diff| i if diff > steps * 0.05 }

      if indices.any?
        indices = indices.sort.uniq
        selected = [indices.first]
        indices.each do |index|
          selected << index if (index - selected.last) > 5
        end
      end
      selected
    end
  end
end
