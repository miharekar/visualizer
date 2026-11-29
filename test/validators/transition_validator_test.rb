require "test_helper"

class TransitionValidatorTest < ActiveSupport::TestCase
  GRAPH = {
    "unconfirmed" => %w[active],
    "active" => %w[disabled],
    "disabled" => %w[active]
  }.freeze

  setup do
    graph = GRAPH
    @subject = Class.new(ApplicationRecord) do
      self.table_name = "users"

      validates :account_status, transition: {allowed: graph}

      def self.name = "TransitionSubject"
    end
  end

  test "a new record can start in a state that isn't reachable from the column default" do
    record = @subject.new(account_status: "disabled")

    assert_not_includes GRAPH.fetch("unconfirmed"), "disabled"
    assert record.valid?, record.errors.full_messages.to_sentence
  end

  test "an allowed edge is valid" do
    record = persisted("unconfirmed")
    record.account_status = "active"

    assert record.valid?
  end

  test "a disallowed edge is invalid with a readable message" do
    record = persisted("unconfirmed")
    record.account_status = "disabled"

    assert_not record.valid?
    assert_equal ["can't change from unconfirmed to disabled"], record.errors[:account_status]
  end

  test "an unchanged value is valid" do
    record = persisted("active")
    record.account_status = "active"

    assert record.valid?
  end

  private

  def persisted(status)
    user = create(:user, account_status: status)
    @subject.find(user.id)
  end
end
