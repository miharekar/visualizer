require "test_helper"

class ShotInformation::RemoteTest < ActiveSupport::TestCase
  def stored(shot)
    JSON.parse(Zlib.gunzip(ShotInformation.remote_service.download("shots/#{shot.id}")))
  end

  def with_upload(handler)
    service = ShotInformation.remote_service
    service.define_singleton_method(:upload, &handler)
    yield
  ensure
    service.singleton_class.remove_method(:upload)
  end

  test "saving writes an object and sets the shot columns without bumping updated_at" do
    shot = create(:shot, updated_at: 1.day.ago)
    updated_at = shot.reload.updated_at
    information = create(:shot_information, shot:, data: {"a" => [1, 2.5]}, timeframe: [0, 1], brewdata: {"parser" => "Parsers::Gaggiuino"}, profile_fields: {"title" => "x"})

    assert_equal({"data" => {"a" => [1, 2.5]}, "timeframe" => [0, 1], "brewdata" => {"parser" => "Parsers::Gaggiuino"}, "profile_fields" => {"title" => "x"}, "extra" => nil}, stored(shot))
    shot.reload
    assert_equal "Parsers::Gaggiuino", shot.parser
    assert_equal information.has_profile?, shot.has_profile
    assert_equal updated_at, shot.updated_at
  end

  test "parser falls back to DecentTcl and has_profile reflects the profile" do
    shot = create(:shot)
    create(:shot_information, shot:, profile_fields: {"advanced_shot" => [], "profile_notes" => "n"})

    assert_equal "Parsers::DecentTcl", shot.reload.parser
    assert shot.has_profile
  end

  test "editing brewdata in place uploads again" do
    shot = create(:shot)
    information = create(:shot_information, shot:, brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "1"}})
    information.brewdata["g"]["k"] = "2"
    information.save

    assert_equal "2", stored(shot).dig("brewdata", "g", "k")
  end

  test "creating with all columns nil still uploads and sets parser" do
    shot = create(:shot)

    ShotInformation.create!(shot:)

    assert_equal({"data" => nil, "timeframe" => nil, "brewdata" => nil, "profile_fields" => nil, "extra" => nil}, stored(shot))
    assert_equal "Parsers::DecentTcl", shot.reload.parser
  end

  test "unchanged save does not upload" do
    information = create(:shot_information)
    calls = 0

    with_upload(proc { |*, **| calls += 1 }) { information.save }

    assert_equal 0, calls
  end

  test "failed upload rolls back the save" do
    shot = create(:shot)

    with_upload(proc { |*, **| raise "boom" }) do
      assert_raises(RuntimeError) { build(:shot_information, shot:).save }
    end

    assert_nil shot.reload.information
    assert_nil shot.parser
  end

  test "destroying the shot deletes the object" do
    shot = create(:shot)
    create(:shot_information, shot:)
    assert stored(shot)

    perform_enqueued_jobs { shot.destroy }

    assert_raises(ActiveStorage::FileNotFoundError) { ShotInformation.remote_service.download("shots/#{shot.id}") }
  end

  test "a failing delete does not make destroy raise and leaves a job to retry" do
    shot = create(:shot)
    create(:shot_information, shot:)
    service = ShotInformation.remote_service
    service.define_singleton_method(:delete) { |*| raise "r2 down" }

    assert_enqueued_with(job: ShotDataDeleteJob, args: [shot.id]) { shot.destroy! }
    assert_not Shot.exists?(shot.id)
  ensure
    service.singleton_class.remove_method(:delete)
  end

  test "delete job is a no-op when the object is already gone" do
    shot = create(:shot)
    create(:shot_information, shot:)

    2.times { ShotDataDeleteJob.perform_now(shot.id) }

    assert_not ShotInformation.remote_service.exist?("shots/#{shot.id}")
  end
end
