class SessionCleanupJob < ApplicationJob
  queue_as :low

  def perform
    Session.where(updated_at: ..Session::TTL.ago).delete_all
  end
end
