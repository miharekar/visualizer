class UnconfirmedUserCleanupJob < ApplicationJob
  queue_as :low

  def perform
    User.unconfirmed.where(created_at: ..User::Account::CONFIRMATION_WINDOW.ago).where.missing(:shots).destroy_all
  end
end
