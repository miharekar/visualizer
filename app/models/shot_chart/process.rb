class ShotChart
  module Process
    DATA_LABELS_TO_IGNORE = %w[espresso_resistance espresso_resistance_weight espresso_state_change].freeze

    def process_data(parsed_shot, label_suffix: nil)
      to_fahrenheit = user&.wants_fahrenheit?
      conversion = temperature_conversion(parsed_shot, to_fahrenheit)
      series = parsed_shot.data.filter_map do |label, data|
        next if DATA_LABELS_TO_IGNORE.include?(label)
        next if !data.respond_to?(:map) || data.blank?

        [label, data]
      end
      times = times_in_milliseconds(parsed_shot.timeframe, series.map { |_label, data| data.size }.max.to_i)
      series.to_h do |label, data|
        times_10 = label == "espresso_water_dispensed"
        convert = label.include?("temperature") ? conversion : nil
        data = data.map.with_index do |v, i|
          v = v.to_f
          v *= 10 if times_10
          if convert == :to_fahrenheit
            v = (v * 9 / 5) + 32
          elsif convert == :to_celsius
            v = (v - 32) * 5 / 9
          end
          v = nil if v.negative?
          [times[i], v&.truncate(4)]
        end
        [[label, label_suffix].join, data]
      end
    end

    private

    def temperature_conversion(parsed_shot, to_fahrenheit)
      if to_fahrenheit && !parsed_shot.fahrenheit?
        :to_fahrenheit
      elsif !to_fahrenheit && parsed_shot.fahrenheit?
        :to_celsius
      end
    end

    def times_in_milliseconds(timeframe, length)
      timeframe_count = timeframe.count
      timeframe_last = timeframe.last.to_f
      timeframe_diff = (timeframe_last + timeframe.first.to_f) / timeframe_count.to_f
      Array.new(length) do |i|
        t = i < timeframe_count ? timeframe[i] : timeframe_last + ((i - timeframe_count + 1) * timeframe_diff)
        t.to_f * 1000
      end
    end
  end
end
