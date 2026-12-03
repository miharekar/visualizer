module YearlyBrew::Rhythm
  prepend MemoWise

  MIN_RHYTHM_SHOTS = 20
  EARLY_HOURS = 4..8
  EVENING_HOURS = [*17..23, *0..3].freeze
  WEEKDAYS = %i[monday tuesday wednesday thursday friday saturday sunday].freeze

  Pattern = Data.define(:shots, :hours, :peak_hour, :weekdays, :peak_weekday, :streak_days, :streak_from, :streak_to, :biggest_day, :biggest_day_shots, :early_share, :evening_share, :weekend_share)

  memo_wise def rhythm
    if rows.size >= MIN_RHYTHM_SHOTS
      hours = Array.new(24) { |hour| rows.count { it.hour == hour } }
      weekdays = Array.new(7) { |index| rows.count { it.date.cwday == index + 1 } }
      streak = longest_streak
      biggest_day, biggest_day_shots = rows.map(&:date).tally.min_by { |date, count| [-count, date] }

      Pattern.new(
        shots: rows.size,
        hours:,
        peak_hour: hours.index(hours.max),
        weekdays:,
        peak_weekday: WEEKDAYS[weekdays.index(weekdays.max)],
        streak_days: streak.size,
        streak_from: streak.first,
        streak_to: streak.last,
        biggest_day:,
        biggest_day_shots:,
        early_share: share { EARLY_HOURS.cover?(it.hour) },
        evening_share: share { EVENING_HOURS.include?(it.hour) },
        weekend_share: share { it.date.cwday > 5 }
      )
    end
  end

  private

  def longest_streak
    rows.map(&:date).uniq.sort.slice_when { |previous, date| date != previous + 1 }.max_by(&:size)
  end

  def share(&)
    rows.count(&) / rows.size.to_f
  end
end
