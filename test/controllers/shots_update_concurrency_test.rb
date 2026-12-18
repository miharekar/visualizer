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

  test "concurrent re-uploads adding notes do not hit the rich text unique constraint" do
    content = Rails.root.join("test/files/20210921T085910.shot").read
    shot = Shot.from_file(@user, content.sub("espresso_notes {Neat.}", "espresso_notes {}"))
    shot.save!
    assert_nil shot.rich_text_espresso_notes

    auth = {"HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(@user.email, "password")}
    held = Queue.new
    release = Queue.new
    statuses = []

    hold_uploads_of(:hold_upload, held, release) do
      first = Thread.new do
        Thread.current[:hold_upload] = true
        open_session do |session|
          session.host! "example.com"
          session.post upload_api_shots_url, headers: auth, params: {file: Rack::Test::UploadedFile.new(StringIO.new(content), "application/octet-stream", original_filename: "file.shot")}
          statuses << session.response.status
        end
      end
      held.pop

      second = Thread.new do
        open_session do |session|
          session.host! "example.com"
          session.post upload_api_shots_url, headers: auth, params: {file: Rack::Test::UploadedFile.new(StringIO.new(content), "application/octet-stream", original_filename: "file.shot")}
          statuses << session.response.status
        end
      end
      assert wait_for_blocked_query
      assert second.alive?
      release << true
      [first, second].each(&:join)
    end

    assert_equal [200, 200], statuses
    assert_equal "Neat.", shot.reload.espresso_notes.to_plain_text
  end

  test "concurrent uploads with coffee management share one roaster and coffee bag" do
    @user.update!(coffee_management: "on")
    content = Rails.root.join("test/files/beanconqueror_real.json").read
    held = Queue.new
    release = Queue.new
    original = Roaster.method(:create)
    Roaster.define_singleton_method(:create) do |*args, **options, &block|
      if Thread.current[:hold_roaster]
        held << true
        release.pop
      end
      original.call(*args, **options, &block)
    end

    second = Thread.new do
      Thread.current[:hold_roaster] = true
      Shot.from_file(User.find(@user.id), content)
    end
    held.pop
    first = Thread.new { Shot.from_file(User.find(@user.id), content) }
    wait_for_blocked_query || first.join
    release << true
    shots = [first, second].map(&:value)

    assert_equal 1, shots.map(&:coffee_bag_id).uniq.size
    assert_equal ["onoma"], @user.roasters.pluck(:name)
    assert_equal ["Holm"], @user.coffee_bags.pluck(:name)
  ensure
    release << true
    Roaster.singleton_class.remove_method(:create)
  end
end
