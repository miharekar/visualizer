class ShotDataDeleteJob < ApplicationJob
  queue_as :low

  retry_on StandardError, wait: :polynomially_longer, attempts: 10

  def perform(shot_id)
    ShotData.delete(shot_id)
  end
end
