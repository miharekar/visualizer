require "test_helper"

class ShotInformation::ParallelTest < ActiveSupport::TestCase
  def pending_informations(count)
    count.times.map do
      information = create(:shot_information)
      ShotInformation.remote_service.delete(ShotInformation.remote_key(information.shot_id))
      Shot.where(id: information.shot_id).update_all(parser: nil) # rubocop:disable Rails/SkipsModelValidations
      information
    end
  end

  def wrap_service(method, wrapper)
    service = ShotInformation.remote_service
    original = service.method(method)
    service.define_singleton_method(method) { |*args, **kwargs| wrapper.call(original, *args, **kwargs) }
    yield
  ensure
    service.singleton_class.remove_method(method)
  end

  def elapsed
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  end

  test "backfill uploads overlap" do
    infos = pending_informations(16)

    seconds = wrap_service(:upload, ->(original, *args, **kwargs) { sleep(0.15) && original.call(*args, **kwargs) }) do
      elapsed { ShotInformation.backfill_now(from: infos.map(&:shot_id).min, to: nil, limit: 16) }
    end

    assert_operator seconds, :<, 1.0
    assert_equal [], Shot.where(id: infos.map(&:shot_id), parser: nil).ids
  end

  test "check downloads overlap" do
    infos = 16.times.map { create(:shot_information) }
    counts = nil

    seconds = wrap_service(:download, ->(original, *args, **kwargs) { sleep(0.15) && original.call(*args, **kwargs) }) do
      elapsed { _, counts = ShotInformation.check_now(from: infos.map(&:shot_id).min, to: nil, limit: 16) }
    end

    assert_operator seconds, :<, 1.0
    assert_equal({checked: 16, missing: 0, mismatched: 0, fixed: 0}, counts)
  end

  test "an upload error propagates and leaves the parser unset" do
    infos = pending_informations(5)
    failing = infos[2]

    error = wrap_service(:upload, ->(original, key, *args, **kwargs) { key.end_with?(failing.shot_id) ? raise("r2 down") : original.call(key, *args, **kwargs) }) do
      assert_raises(RuntimeError) { ShotInformation.backfill_now(from: infos.map(&:shot_id).min, to: nil, limit: 5) }
    end

    assert_equal "r2 down", error.message
    assert_nil failing.shot.reload.parser
    assert_equal [], Shot.where(id: (infos - [failing]).map(&:shot_id), parser: nil).ids
  end

  test "a failed download does not skip the locked re-check of rows that downloaded" do
    infos = 3.times.map { create(:shot_information, data: {"v" => "old"}) }
    broken, failing, fine = infos
    ShotInformation.remote_service.upload(ShotInformation.remote_key(broken.shot_id), StringIO.new(Zlib.gzip({"data" => {}}.to_json)))

    wrap_service(:download, ->(original, key, *args, **kwargs) { key.end_with?(failing.shot_id) ? raise("r2 down") : original.call(key, *args, **kwargs) }) do
      assert_raises(RuntimeError) { ShotInformation.check_now(from: infos.map(&:shot_id).min, to: nil, limit: 3) }
    end

    assert_equal :ok, broken.remote_status
    assert_equal :ok, fine.remote_status
  end

  test "worker threads run no database queries" do
    infos = pending_informations(4)
    sql_threads = Concurrent::Array.new
    worker_threads = Concurrent::Array.new
    subscription = ActiveSupport::Notifications.subscribe("sql.active_record") { sql_threads << Thread.current }

    %i[upload download].each do |method|
      wrap_service(method, ->(original, *args, **kwargs) { worker_threads << Thread.current && original.call(*args, **kwargs) }) do
        if method == :upload
          ShotInformation.backfill_now(from: infos.map(&:shot_id).min, to: nil, limit: 4)
        else
          ShotInformation.check_now(from: infos.map(&:shot_id).min, to: nil, limit: 4)
        end
      end
    end

    assert_not_empty worker_threads
    assert_not_includes worker_threads, Thread.current
    assert_equal [Thread.current], sql_threads.uniq
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end
end
