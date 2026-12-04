require "test_helper"

class ShotsUpdateConcurrencyTest < ActionDispatch::IntegrationTest
  self.use_transactional_tests = false

  setup do
    host! "example.com"
    @user = create(:user, :premium, email: "concurrency-#{SecureRandom.hex(4)}@example.com")
    sign_in(@user)
  end

  teardown do
    @user.shots.destroy_all
    @user.sessions.destroy_all
    @user.destroy
  end

  def wait_for_blocked_query
    50.times do
      return true if ActiveRecord::Base.uncached { ActiveRecord::Base.connection.select_value("SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'") }.to_i.positive?

      sleep 0.1
    end
    false
  end

  def stored_brewdata(shot)
    JSON.parse(Zlib.gunzip(ShotData.download(shot.id)))["brewdata"]
  end

  def hold_uploads_of(thread_flag, held, release)
    service = ShotData.remote_service
    original = service.method(:upload)
    service.define_singleton_method(:upload) do |*args, **options|
      if Thread.current[thread_flag]
        held << true
        release.pop
      end
      original.call(*args, **options)
    end
    yield
  ensure
    service.singleton_class.remove_method(:upload)
  end

  test "a re-upload waits for a concurrent edit and its data wins" do
    content = Rails.root.join("test/files/beanconqueror_real.json").read
    shot = Shot.from_file(@user, content)
    shot.save!

    held = Queue.new
    release = Queue.new
    edit = Thread.new do
      Shot.transaction do
        locked = Shot.find(shot.id)
        locked.lock!
        locked.shot_data.brewdata["bean"]["name"] = "Edited"
        locked.shot_data_will_change!
        locked.save!
        held << true
        release.pop
      end
    end
    held.pop

    reupload = Thread.new do
      again = Shot.from_file(@user, content.sub("\"Holm\"", "\"Reuploaded\""))
      again.save!
    end
    assert wait_for_blocked_query
    assert reupload.alive?
    release << true
    [edit, reupload].each(&:join)

    assert_equal "Reuploaded", stored_brewdata(shot).dig("bean", "name")
  end

  test "an edit waits for a concurrent re-upload and is applied against the new upload" do
    content = Rails.root.join("test/files/beanconqueror_real.json").read
    shot = Shot.from_file(@user, content)
    shot.save!

    held = Queue.new
    release = Queue.new
    edit = nil
    hold_uploads_of(:hold_upload, held, release) do
      reupload = Thread.new do
        Thread.current[:hold_upload] = true
        Shot.transaction do
          again = Shot.from_file(@user, content.sub("\"Holm\"", "\"NEW\""))
          again.save!
        end
      end
      held.pop

      edit = Thread.new { patch shot_url(shot), params: {shot: {profile_title: shot.profile_title, brewdata: {"brew/grind_size" => "9"}}} }
      assert wait_for_blocked_query
      assert edit.alive?
      release << true
      [reupload, edit].each(&:join)
    end

    assert_response :see_other
    brewdata = stored_brewdata(shot)
    assert_equal "NEW", brewdata.dig("bean", "name")
    assert_equal "9", brewdata.dig("brew", "grind_size")
  end
end
