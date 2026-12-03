class ShotDataDeleteJob < ApplicationJob
  queue_as :low

  retry_on StandardError, wait: :polynomially_longer, attempts: 10

  def perform(shot_id)
    ShotInformation.delete_remote_now(shot_id)
  end
end
