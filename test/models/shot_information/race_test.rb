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
end
