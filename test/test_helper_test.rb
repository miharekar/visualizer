require "test_helper"

class TestHelperTest < ActiveSupport::TestCase
  test "capture_appsignal_messages restores the original set_message" do
    original = Appsignal.method(:set_message)

    messages = capture_appsignal_messages { Appsignal.set_message("captured") }

    assert_equal ["captured"], messages
    assert Appsignal.respond_to?(:set_message)
    assert_equal original, Appsignal.method(:set_message)
  end

  test "capture_appsignal_messages restores set_message when the block raises" do
    original = Appsignal.method(:set_message)

    assert_raises(RuntimeError) { capture_appsignal_messages { raise "boom" } }

    assert_equal original, Appsignal.method(:set_message)
  end

  test "with_credentials leaves no trace once the block is done" do
    with_credentials(creem: {api_key: "k"}) do
      assert_equal "k", Rails.application.credentials.creem.api_key
    end

    assert_not Rails.application.credentials.singleton_class.method_defined?(:creem, false)
    assert_nil Rails.application.credentials.creem
  end
end
