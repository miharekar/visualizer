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
  def with_credentials(**entries)
    credentials = Rails.application.credentials
    entries.each { |name, value| credentials.define_singleton_method(name) { ActiveSupport::OrderedOptions.new.merge!(value) } }
    yield
  ensure
    entries.each_key { |name| credentials.singleton_class.remove_method(name) }
  end

  def count_shot_data_downloads
    service = ShotData.remote_service
    original = service.method(:download)
    downloads = Concurrent::AtomicFixnum.new
    service.define_singleton_method(:download) do |*args, **options|
      downloads.increment
      original.call(*args, **options)
    end
    yield
    downloads.value
  ensure
    service.singleton_class.remove_method(:download)
  end

  def count_shot_data_uploads
    service = ShotData.remote_service
    original = service.method(:upload)
    uploads = Concurrent::AtomicFixnum.new
    service.define_singleton_method(:upload) do |*args, **options|
      uploads.increment
      original.call(*args, **options)
    end
    yield
    uploads.value
  ensure
    service.singleton_class.remove_method(:upload)
  end

  def peak_shot_data_downloads
    service = ShotData.remote_service
    original = service.method(:download)
    active = Concurrent::AtomicFixnum.new
    peak = Concurrent::AtomicFixnum.new
    service.define_singleton_method(:download) do |*args, **options|
      current = active.increment
      peak.update { [it, current].max }
      sleep 0.2
      original.call(*args, **options)
    ensure
      active.decrement
    end
    yield
    peak.value
  ensure
    service.singleton_class.remove_method(:download)
  end

  def capture_appsignal_messages
    messages = []
    original = Appsignal.method(:set_message)
    Appsignal.define_singleton_method(:set_message) { |message| messages << message }
    yield
    messages
  ensure
    Appsignal.define_singleton_method(:set_message, original)
  end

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
