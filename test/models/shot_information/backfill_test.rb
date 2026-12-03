require "test_helper"

class ShotInformation::BackfillTest < ActiveSupport::TestCase
  def pending_information(**)
    information = create(:shot_information, **)
    ShotInformation.remote_service.delete("shots/#{information.shot_id}")
    Shot.where(id: information.shot_id).update_all(parser: nil, has_profile: false) # rubocop:disable Rails/SkipsModelValidations
    information
  end

  def exists?(information)
    ShotInformation.remote_service.exist?("shots/#{information.shot_id}")
  end

  test "backfill uploads and sets columns for pending shots, skips done ones" do
    pending = pending_information(brewdata: {"parser" => "Parsers::Gaggiuino"})
    done = create(:shot_information)
    ShotInformation.remote_service.delete("shots/#{done.shot_id}")
    updated_at = pending.shot.reload.updated_at

    ShotInformation.backfill_now

    assert exists?(pending)
    assert_not exists?(done)
    assert_equal "Parsers::Gaggiuino", pending.shot.reload.parser
    assert_equal updated_at, pending.shot.updated_at
  end

  def walk(limit: 1)
    cursor = nil
    steps = 0
    uploaded = []
    service = ShotInformation.remote_service
    original = service.method(:upload)
    service.define_singleton_method(:upload) { |key, *args, **kwargs| uploaded << key && original.call(key, *args, **kwargs) }
    loop do
      steps += 1
      flunk "cursor did not terminate" if steps > 10
      cursor, = yield(cursor, limit)
      break unless cursor
    end
    [steps, uploaded]
  ensure
    service.singleton_class.remove_method(:upload)
  end

  test "backfill sets has_profile from the profile" do
    information = pending_information(profile_fields: {"advanced_shot" => [], "profile_notes" => "n"})
    plain = pending_information

    ShotInformation.backfill_now

    assert information.shot.reload.has_profile
    assert_not plain.shot.reload.has_profile
  end

  test "backfill walks the cursor and processes each row once" do
    infos = 3.times.map { pending_information }

    steps, uploaded = walk { |cursor, limit| ShotInformation.backfill_now(after: cursor, limit:) }

    assert_equal 4, steps
    assert_equal infos.map { "shots/#{it.shot_id}" }.sort, uploaded.sort
  end

  test "check walks the cursor and processes each row once" do
    infos = 3.times.map { create(:shot_information) }
    checked = 0

    steps, uploaded = walk do |cursor, limit|
      last, counts = ShotInformation.check_now(after: cursor, limit:)
      checked += counts[:checked]
      [last]
    end

    assert_equal 4, steps
    assert_equal infos.size, checked
    assert_empty uploaded
  end

  test "backfill returns a cursor while the batch is full" do
    first = pending_information
    second = pending_information

    cursor = ShotInformation.backfill_now(from: [first, second].min_by(&:shot_id).shot_id, to: nil, limit: 1)

    assert cursor
  end

  test "job backfills and chains until done" do
    information = pending_information

    perform_enqueued_jobs { ShotDataBackfillJob.perform_later }

    assert exists?(information)
    assert_equal "Parsers::DecentTcl", information.shot.reload.parser
  end

  test "partitions cover the whole uuid space" do
    information = pending_information

    ShotInformation.backfill_later(partitions: 4)
    perform_enqueued_jobs

    assert_equal "Parsers::DecentTcl", information.shot.reload.parser
  end

  test "check fixes missing and mismatched objects" do
    missing = create(:shot_information)
    mismatched = create(:shot_information)
    fine = create(:shot_information)
    ShotInformation.remote_service.delete("shots/#{missing.shot_id}")
    ShotInformation.remote_service.upload("shots/#{mismatched.shot_id}", StringIO.new(Zlib.gzip({"data" => {}}.to_json)))
    ids = [missing, mismatched, fine].map(&:shot_id)

    last, counts = ShotInformation.check_now(from: ids.min, to: nil, limit: 1000)

    assert_nil last
    assert_operator counts[:checked], :>=, 3
    assert_operator counts[:missing], :>=, 1
    assert_operator counts[:mismatched], :>=, 1
    assert_equal counts[:missing] + counts[:mismatched], counts[:fixed]
    assert_equal [:ok] * 3, [missing, mismatched, fine].map(&:remote_status)
  end
end
