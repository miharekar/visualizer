require "test_helper"

class CreemWebhookHandlerTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = create(:user)
    @expires_at = 1.month.from_now.change(usec: 0)
  end

  CreemWebhookHandler::EVENTS.each do |event|
    test "#{event} fetches the subscription fresh and syncs it" do
      stub_subscription("sub_1", status: "active")
      event_name = event.sub("_", ".")
      object = (event == "checkout_completed") ? {"subscription" => {"id" => "sub_1"}} : {"id" => "sub_1", "status" => "past_due"}

      with_creem { handler_for("eventType" => event_name, "object" => object).handle }

      assert_requested :get, subscription_url, query: {subscription_id: "sub_1"}, times: 1
      assert_equal @expires_at, @user.reload.premium_expires_at
      assert_equal "cust_1", @user.creem_customer_id
      assert_equal "active", @user.subscription_status
    end
  end

  CreemWebhookHandler::STATUSES.each do |creem_status, status|
    test "maps Creem #{creem_status} to #{status}" do
      stub_subscription("sub_1", status: creem_status)

      with_creem { handle_subscription_event("sub_1") }

      assert_equal status, @user.reload.subscription_status
    end
  end

  test "a stale event snapshot can't regress the state" do
    stub_subscription("sub_1", status: "active")

    with_creem { handler_for("eventType" => "subscription.past_due", "object" => {"id" => "sub_1", "status" => "past_due", "current_period_end_date" => 1.day.ago.iso8601}).handle }

    assert_equal "active", @user.reload.subscription_status
    assert_equal @expires_at, @user.premium_expires_at
  end

  test "an unknown status keeps the previous one, reports it and still updates the expiry" do
    @user.update!(subscription_status: "trialing")
    stub_subscription("sub_1", status: "mystery")

    messages = capture_appsignal_messages { with_creem { handle_subscription_event("sub_1") } }

    assert_equal "trialing", @user.reload.subscription_status
    assert_equal @expires_at, @user.premium_expires_at
    assert_equal 1, messages.size
    assert_includes messages.first, "mystery"
  end

  test "finds the user by customer id first, then metadata user id, then email" do
    by_customer = create(:user, creem_customer_id: "cust_1")
    stub_subscription("sub_1", status: "active", metadata: {"user_id" => @user.id}, email: @user.email)

    with_creem { handle_subscription_event("sub_1") }

    assert_equal "active", by_customer.reload.subscription_status
    assert_nil @user.reload.subscription_status
  end

  test "finds the user by metadata user id before email" do
    other = create(:user)
    stub_subscription("sub_1", status: "active", metadata: {"user_id" => @user.id}, email: other.email)

    with_creem { handle_subscription_event("sub_1") }

    assert_equal "active", @user.reload.subscription_status
    assert_nil other.reload.subscription_status
  end

  test "raises when no user matches" do
    stub_subscription("sub_1", status: "active", email: "nobody@example.com")

    assert_raises(Creem::UserNotFoundError) { with_creem { handle_subscription_event("sub_1") } }
  end

  test "a paid event resumes suspended coffee management" do
    @user.update!(coffee_management: "on")
    @user.subscription.lapse
    stub_subscription("sub_1", status: "active")

    assert_enqueued_with(job: CoffeeManagementUpdateJob) do
      with_creem { handle_subscription_event("sub_1") }
    end

    assert @user.reload.coffee_management_on?
  end

  test "ignores events that are not handled" do
    assert_nil handler_for("eventType" => "update_premium_expiry").handle
    assert_nil handler_for("eventType" => "sleep").handle
    assert_nil handler_for({}).handle
    assert_not_requested :get, subscription_url
  end

  private

  def handler_for(payload)
    CreemWebhookHandler.allocate.tap { it.instance_variable_set(:@payload, payload) }
  end

  def handle_subscription_event(id)
    handler_for("eventType" => "subscription.paid", "object" => {"id" => id}).handle
  end

  def with_creem(&)
    with_credentials(creem: {api_key: "test-key"}, &)
  end

  def subscription_url
    "https://test-api.creem.io/v1/subscriptions"
  end

  def stub_subscription(id, status:, metadata: {}, email: @user.email)
    body = {"id" => id, "status" => status, "current_period_end_date" => @expires_at.iso8601, "customer" => {"id" => "cust_1", "email" => email}, "metadata" => metadata}
    stub_request(:get, subscription_url).with(query: {subscription_id: id}).to_return(status: 200, body: body.to_json)
  end
end
