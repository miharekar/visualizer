class ShotDataCheckJob < ApplicationJob
  queue_as :shot_data

  def perform(from = nil, to = nil, after = nil, totals = ShotInformation::Backfill::CHECK_COUNTS)
    last, counts = ShotInformation.check_now(from:, to:, after:)
    totals = totals.merge(counts) { |_, total, count| total + count }

    if last
      self.class.perform_later(from, to, last, totals)
    else
      Rails.logger.info "ShotDataCheckJob #{from}...#{to} done: #{totals}"
    end
  end
end
