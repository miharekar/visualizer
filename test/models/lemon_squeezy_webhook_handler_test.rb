require "test_helper"

class LemonSqueezyWebhookHandlerTest < ActiveSupport::TestCase
  setup do
    @user = create(:user, lemon_squeezy_customer_id: "42")
    @renews_at = 1.month.from_now.change(usec: 0)
  end

  LemonSqueezyWebhookHandler::STATUSES.each do |lemon_status, status|
    test "maps Lemon Squeezy #{lemon_status} to #{status}" do
      stub_subscription(status: lemon_status)

      with_lemon_squeezy { handler_for("subscription_updated").handle }

      assert_equal status, @user.reload.subscription_status
      assert_equal @renews_at, @user.premium_expires_at
    end
  end

  LemonSqueezyWebhookHandler::EVENTS.each do |event|
    test "#{event} syncs the subscription" do
      stub_subscription(status: "active")

      with_lemon_squeezy { handler_for(event).handle }

      assert_equal "active", @user.reload.subscription_status
    end
  end

  test "uses ends_at over renews_at when present" do
    ends_at = 3.days.from_now.change(usec: 0)
    stub_subscription(status: "cancelled", ends_at: ends_at.iso8601)

    with_lemon_squeezy { handler_for("subscription_updated").handle }

    assert_equal ends_at, @user.reload.premium_expires_at
    assert_equal "canceling", @user.subscription_status
  end

  test "an unknown status keeps the previous one, reports it and still updates the expiry" do
    @user.update!(subscription_status: "active")
    stub_subscription(status: "mystery")

    messages = capture_appsignal_messages { with_lemon_squeezy { handler_for("subscription_updated").handle } }

    assert_equal "active", @user.reload.subscription_status
    assert_equal @renews_at, @user.premium_expires_at
    assert_includes messages.first, "mystery"
  end

  test "users with a Creem customer id are left to Creem" do
    @user.update!(creem_customer_id: "cust_1")
    stub_subscription(status: "active")

    with_lemon_squeezy { handler_for("subscription_updated").handle }

    assert_not_requested :get, "https://api.lemonsqueezy.com/v1/subscriptions/7"
    assert_nil @user.reload.subscription_status
    assert_nil @user.premium_expires_at
  end

  test "a failing update is raised instead of skipped" do
    @user.assign_attributes(public: true, name: nil)
    @user.save!(validate: false)
    stub_subscription(status: "active")

    assert_raises(ActiveRecord::RecordInvalid) { with_lemon_squeezy { handler_for("subscription_updated").handle } }
  end

  test "missing signature raises SignatureVerificationError" do
    request = ActionDispatch::TestRequest.create
    request.env["RAW_POST_DATA"] = "{}"

    with_credentials(lemon_squeezy: {webhook_secret: "secret"}) do
      assert_raises(LemonSqueezy::SignatureVerificationError) { LemonSqueezyWebhookHandler.new(request) }
    end
  end

  test "ignores events that are not handled" do
    assert_nil handler_for("update_premium_expiry").handle
    assert_nil handler_for("sleep").handle
    assert_nil LemonSqueezyWebhookHandler.allocate.tap { it.instance_variable_set(:@payload, {}) }.handle
  end

  private

  def handler_for(event)
    payload = {"meta" => {"event_name" => event}, "data" => {"id" => "7", "attributes" => {"customer_id" => "42", "user_email" => @user.email}}}
    LemonSqueezyWebhookHandler.allocate.tap { it.instance_variable_set(:@payload, payload) }
  end

  def with_lemon_squeezy(&)
    with_credentials(lemon_squeezy: {api_key: "test-key"}, &)
  end

  def stub_subscription(status:, ends_at: nil)
    body = {"data" => {"attributes" => {"status" => status, "ends_at" => ends_at, "renews_at" => @renews_at.iso8601}}}
    stub_request(:get, "https://api.lemonsqueezy.com/v1/subscriptions/7").to_return(status: 200, body: body.to_json)
  end
end
