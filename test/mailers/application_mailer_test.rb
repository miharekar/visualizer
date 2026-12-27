require "test_helper"

class ApplicationMailerTest < ActionMailer::TestCase
  include ActiveJob::TestHelper

  class FailingDelivery
    cattr_accessor :error

    def initialize(_settings); end

    def deliver!(_mail)
      raise error
    end
  end

  setup do
    @user = create(:user)
    ActionMailer::Base.add_delivery_method :failing, FailingDelivery
    @delivery_method = PasswordsMailer.delivery_method
    PasswordsMailer.delivery_method = :failing
  end

  teardown { PasswordsMailer.delivery_method = @delivery_method }

  test "retries delivery when the connection is reset" do
    FailingDelivery.error = Errno::ECONNRESET.new

    PasswordsMailer.reset(@user).deliver_later

    assert_nothing_raised { perform_enqueued_jobs(at: Time.current) }
    assert_performed_jobs 1, only: ActionMailer::MailDeliveryJob
    assert_equal [1], enqueued_jobs.pluck("executions")
  end

  test "skips inactive recipients" do
    FailingDelivery.error = Postmark::InactiveRecipientError.new(406)

    PasswordsMailer.reset(@user).deliver_later

    assert_nothing_raised { perform_enqueued_jobs }
    assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob
  end

  test "raises other delivery errors" do
    FailingDelivery.error = Postmark::InvalidApiKeyError.new

    PasswordsMailer.reset(@user).deliver_later

    assert_raises(Postmark::InvalidApiKeyError) { perform_enqueued_jobs }
  end
end
