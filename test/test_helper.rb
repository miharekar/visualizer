ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"

require "rails/test_help"
require "webmock/minitest"

ActiveModel::SecurePassword.min_cost = true

module ActiveSupport
  class TestCase
    include ActiveJob::TestHelper
    include FactoryBot::Syntax::Methods

    parallelize(workers: :number_of_processors)

    setup { WebMock.disable_net_connect! }

    teardown { WebMock.reset! }
  end
end

class ActiveSupport::TestCase
  def assert_transition_graph(record, attribute, graph)
    assert_equal record.class.defined_enums.fetch(attribute.to_s).keys.sort, graph.keys.sort, "every #{attribute} needs a row in the graph"
    graph.keys.product(graph.keys).each do |from, to|
      next if from == to

      record.update_column(attribute, from) # rubocop:disable Rails/SkipsModelValidations
      record.public_send(:"#{attribute}=", to)
      record.validate
      assert_equal graph[from].include?(to), record.errors[attribute].none?, "#{attribute}: #{from} → #{to}"
    end
  end
end

class ActionDispatch::IntegrationTest
  setup { Rails.cache.clear }

  def sign_in(user)
    post session_url, params: {email: user.email, password: "password"}
  end
end
