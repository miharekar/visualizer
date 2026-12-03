class ShotDataBackfillJob < ApplicationJob
  queue_as :shot_data

  def perform(from = nil, to = nil, after = nil)
    last = ShotInformation.backfill_now(from:, to:, after:)
    self.class.perform_later(from, to, last) if last
  end
end
