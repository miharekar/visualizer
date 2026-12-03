require "test_helper"

class ShotInformation::LockOrderTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @user = create(:user)
    @shot = create(:shot, user: @user)
    @information = create(:shot_information, shot: @shot, data: {"v" => "old"})
    Shot.where(id: @shot.id).update_all(parser: nil) # rubocop:disable Rails/SkipsModelValidations
    @events = {a: Queue.new, b: Queue.new}
  end

  teardown do
    ShotInformation.where(shot_id: @shot.id).delete_all
    @shot.delete
    @user.delete
    ShotInformation.remote_service.delete(ShotInformation.remote_key(@shot.id))
  end

  def gate(pattern, mine, theirs)
    owner = Thread.current
    fired = false
    ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if fired || Thread.current != owner || !payload[:sql].match?(pattern)

      fired = true
      @events[mine] << true
      @events[theirs].pop(timeout: 0.7)
    end
  end

  def run_concurrently(backfill_pattern:, writer_pattern:, &writer)
    subscribers = []
    backfill = Thread.new do
      subscribers << gate(backfill_pattern, :a, :b)
      ShotInformation.backfill_now(from: @shot.id, to: nil, limit: 1)
      nil
    rescue => e
      e
    end
    save = Thread.new do
      subscribers << gate(writer_pattern, :b, :a)
      writer.call
      nil
    rescue => e
      e
    end
    [backfill.value, save.value]
  ensure
    subscribers.each { ActiveSupport::Notifications.unsubscribe(it) }
  end

  test "backfill does not deadlock with an information-only save" do
    errors = run_concurrently(backfill_pattern: /FOR UPDATE/, writer_pattern: /UPDATE "shot_informations"|FOR UPDATE/) do
      ShotInformation.find_by!(shot_id: @shot.id).update!(data: {"v" => "new"})
    end

    assert_equal [nil, nil], errors
    assert_equal({"v" => "new"}, JSON.parse(Zlib.gunzip(ShotInformation.remote_service.download(ShotInformation.remote_key(@shot.id))))["data"])
  end

  test "backfill does not deadlock with destroying the shot" do
    errors = run_concurrently(backfill_pattern: /FOR UPDATE/, writer_pattern: /DELETE FROM "shot_informations"|FOR UPDATE/) do
      Shot.find(@shot.id).destroy
    end

    assert_equal [nil, nil], errors
  end
end
