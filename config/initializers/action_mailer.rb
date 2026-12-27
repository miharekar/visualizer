ActiveSupport.on_load(:action_mailer) do
  ActionMailer::MailDeliveryJob.retry_on Errno::ECONNRESET, Postmark::TimeoutError, wait: :polynomially_longer
end
