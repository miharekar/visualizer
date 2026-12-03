require "test_helper"

class ShotInformation::RaceTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @user = create(:user)
    @shot = create(:shot, user: @user)
    @information = create(:shot_information, shot: @shot, data: {"v" => "old"})
  end

  teardown do
    ShotInformation.where(shot_id: @shot.id).delete_all
    @shot.delete
    @user.delete
    ShotInformation.remote_service.delete(ShotInformation.remote_key(@shot.id))
  end

  def remote_data
    JSON.parse(Zlib.gunzip(ShotInformation.remote_service.download(ShotInformation.remote_key(@shot.id))))["data"]
  end

  def save_concurrently_after_batch_load
    fired = false
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      if !fired && payload[:sql].match?(/SELECT "shot_informations"\.\* FROM "shot_informations"/)
        fired = true
        Thread.new { ShotInformation.find_by!(shot_id: @shot.id).update!(data: {"v" => "new"}) }.join
      end
    end
    yield
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  test "check does not overwrite a concurrent save with a stale row" do
    save_concurrently_after_batch_load { ShotInformation.check_now(from: @shot.id, to: nil, limit: 1) }

    assert_equal({"v" => "new"}, @information.reload.data)
    assert_equal({"v" => "new"}, remote_data)
  end

  test "backfill does not overwrite a concurrent save with a stale row" do
    ShotInformation.remote_service.delete(ShotInformation.remote_key(@shot.id))
    Shot.where(id: @shot.id).update_all(parser: nil) # rubocop:disable Rails/SkipsModelValidations

    save_concurrently_after_batch_load { ShotInformation.backfill_now(from: @shot.id, to: nil, limit: 1) }

    assert_equal({"v" => "new"}, @information.reload.data)
    assert_equal({"v" => "new"}, remote_data)
    assert_equal "Parsers::DecentTcl", @shot.reload.parser
  end

  def save_new_concurrently
    Thread.new { ShotInformation.find_by!(shot_id: @shot.id).update!(data: {"v" => "new"}) }.join
  end

  def with_hook(method, hook)
    service = ShotInformation.remote_service
    original = service.method(method)
    fired = Concurrent::AtomicBoolean.new
    service.define_singleton_method(method) do |*args, **kwargs|
      hook.call if fired.make_true
      original.call(*args, **kwargs)
    end
    yield
  ensure
    service.singleton_class.remove_method(method)
  end

  def pending_backfill
    ShotInformation.remote_service.delete(ShotInformation.remote_key(@shot.id))
    Shot.where(id: @shot.id).update_all(parser: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  test "backfill re-uploads when a concurrent save lands during the upload phase" do
    pending_backfill

    with_hook(:upload, method(:save_new_concurrently)) { ShotInformation.backfill_now(from: @shot.id, to: nil, limit: 1) }

    assert_equal({"v" => "new"}, @information.reload.data)
    assert_equal({"v" => "new"}, remote_data)
    assert_equal "Parsers::DecentTcl", @shot.reload.parser
  end

  test "backfill keeps a concurrent save that lands between the upload phase and finalize" do
    pending_backfill
    owner = Thread.current
    fired = false
    subscriber = Object.new
    concurrent_save = method(:save_new_concurrently)
    subscriber.define_singleton_method(:start) do |*, payload|
      if !fired && Thread.current == owner && payload[:sql].match?(/FOR UPDATE/)
        fired = true
        concurrent_save.call
      end
    end
    subscriber.define_singleton_method(:finish) { |*| }
    subscription = ActiveSupport::Notifications.subscribe("sql.active_record", subscriber)

    ShotInformation.backfill_now(from: @shot.id, to: nil, limit: 1)

    assert_equal({"v" => "new"}, @information.reload.data)
    assert_equal({"v" => "new"}, remote_data)
    assert_equal "Parsers::DecentTcl", @shot.reload.parser
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  test "check keeps a concurrent save when the parallel download sees a mismatch" do
    ShotInformation.remote_service.upload(ShotInformation.remote_key(@shot.id), StringIO.new(Zlib.gzip({"data" => {"v" => "junk"}}.to_json)))

    counts = nil
    with_hook(:download, method(:save_new_concurrently)) { _, counts = ShotInformation.check_now(from: @shot.id, to: nil, limit: 1) }

    assert_equal({"v" => "new"}, @information.reload.data)
    assert_equal({"v" => "new"}, remote_data)
    assert_equal({checked: 1, missing: 0, mismatched: 0, fixed: 0}, counts)
  end

  test "backfill deletes the object when the shot is destroyed during the upload phase" do
    pending_backfill
    shot_id = @shot.id
    destroy_and_delete = lambda do
      Thread.new do
        Shot.find(shot_id).destroy
        ShotInformation.delete_remote_now(shot_id)
      end.join
    end

    with_hook(:upload, destroy_and_delete) { ShotInformation.backfill_now(from: shot_id, to: nil, limit: 1) }

    assert_not ShotInformation.exists?(shot_id:)
    assert_not ShotInformation.remote_service.exist?(ShotInformation.remote_key(shot_id))
  end

  test "backfill finalizes rows that uploaded when a sibling upload fails" do
    pending_backfill
    sibling_shot = create(:shot, user: @user)
    sibling = create(:shot_information, shot: sibling_shot)
    ShotInformation.remote_service.delete(ShotInformation.remote_key(sibling_shot.id))
    Shot.where(id: sibling_shot.id).update_all(parser: nil) # rubocop:disable Rails/SkipsModelValidations
    ids = [@shot.id, sibling_shot.id]
    service = ShotInformation.remote_service
    original = service.method(:upload)
    fired = Concurrent::AtomicBoolean.new
    own_key = ShotInformation.remote_key(@shot.id)
    sibling_key = ShotInformation.remote_key(sibling_shot.id)
    concurrent_save = method(:save_new_concurrently)
    service.define_singleton_method(:upload) do |key, *args, **kwargs|
      raise "r2 down" if key == sibling_key

      concurrent_save.call if key == own_key && fired.make_true
      original.call(key, *args, **kwargs)
    end

    assert_raises(RuntimeError) { ShotInformation.backfill_now(from: ids.min, to: nil, limit: 2) }

    assert_equal({"v" => "new"}, @information.reload.data)
    assert_equal({"v" => "new"}, remote_data)
    assert_nil sibling_shot.reload.parser
  ensure
    service.singleton_class.remove_method(:upload)
    ShotInformation.where(shot_id: sibling_shot.id).delete_all
    sibling_shot.delete
    service.delete(ShotInformation.remote_key(sibling_shot.id))
  end
end
