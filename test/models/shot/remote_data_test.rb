require "test_helper"

class Shot::RemoteDataTest < ActiveSupport::TestCase
  def stored_shot(**information)
    shot = create(:shot, sha: SecureRandom.hex(20))
    create(:shot_information, shot:, **information)
    Shot.find(shot.id)
  end

  def blank_row(shot)
    ShotInformation.where(shot_id: shot.id).update_all(data: nil, timeframe: nil, brewdata: nil, profile_fields: nil, extra: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  def cache_entry(shot)
    Rails.cache.read(Shot.information_cache_key(shot.id), version: shot.reload.information_version)
  end

  def track_cache_threads
    threads = Concurrent::Array.new
    store = Rails.cache
    %i[read read_multi write write_multi fetch fetch_multi delete].each do |method|
      original = store.method(method)
      store.define_singleton_method(method) do |*args, **options, &block|
        threads << Thread.current
        original.call(*args, **options, &block)
      end
    end
    yield
    threads
  ensure
    %i[read read_multi write write_multi fetch fetch_multi delete].each { store.singleton_class.remove_method(it) }
  end

  test "reads come from the R2 object and not from the row" do
    shot = stored_shot(timeframe: [0, 1, 2], brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "v"}}, profile_fields: {"label" => "Foo"}, extra: {"e" => 1})
    blank_row(shot)
    Rails.cache.clear
    shot = Shot.find(shot.id)

    data = shot.shot_data

    assert_equal [0, 1, 2], data.timeframe
    assert_equal({"espresso_weight" => [0, 1]}, data.data)
    assert_equal({"parser" => "Parsers::Gaggiuino", "g" => {"k" => "v"}}, data.brewdata)
    assert_equal({"label" => "Foo"}, data.profile_fields)
    assert_equal({"e" => 1}, data.extra)
    assert_equal "gaggiuino", data.parser_name
    assert_equal [0, 1, 2], shot.default_json(include_information: true)[:timeframe]
    assert_equal "{\n  \"label\": \"Foo\"\n}", data.json_profile
  end

  test "information is nil without touching storage or the row when parser is nil" do
    shot = create(:shot)

    downloads = count_shot_data_downloads { assert_nil Shot.find(shot.id).shot_data }

    assert_equal 0, downloads
  end

  test "a read after a write comes from the cache and a cold read downloads once" do
    shot = stored_shot

    assert_equal 0, count_shot_data_downloads { assert_equal [0, 1], shot.shot_data.timeframe }

    Rails.cache.clear
    fresh = Shot.find(shot.id)
    assert_equal 1, count_shot_data_downloads { 3.times { fresh.shot_data } }
    assert_equal 0, count_shot_data_downloads { Shot.find(shot.id).shot_data }
  end

  test "creating a row sets a version without touching updated_at and caches the uploaded bytes under it" do
    shot = create(:shot, updated_at: 1.day.ago)
    updated_at = shot.reload.updated_at

    create(:shot_information, shot:)

    shot.reload
    assert_not_nil shot.information_version
    assert_equal updated_at, shot.updated_at
    assert_equal ShotInformation.download_remote_body(shot.id), cache_entry(shot)
  end

  test "editing the row bumps the version, keeps updated_at and replaces the cache entry" do
    shot = stored_shot(brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "old"}})
    Shot.where(id: shot.id).update_all(updated_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    before = shot.reload
    version = before.information_version
    updated_at = before.updated_at
    information = ShotInformation.find_by!(shot_id: shot.id)
    information.brewdata["g"]["k"] = "new"

    information.save!

    after = Shot.find(shot.id)
    assert_not_equal version, after.information_version
    assert_not_nil after.information_version
    assert_equal updated_at, after.updated_at
    assert_equal ShotInformation.download_remote_body(shot.id), cache_entry(after)
    assert_equal 0, count_shot_data_downloads { assert_equal "new", after.shot_data.brewdata.dig("g", "k") }
  end

  test "re-uploading a file writes the row and bumps the version" do
    user = create(:user)
    content = File.read("test/files/beanconqueror_real.json")
    shot = Shot.from_file(user, content)
    shot.save!
    version = shot.reload.information_version

    again = Shot.from_file(user, content.sub("\"Holm\"", "\"Reuploaded\""))
    assert_equal shot.id, again.id
    again.save!

    after = Shot.find(shot.id)
    assert_not_equal version, after.information_version
    assert_equal "Reuploaded", ShotInformation.find_by!(shot_id: shot.id).brewdata.dig("bean", "name")
    assert_equal 0, count_shot_data_downloads { assert_equal "Reuploaded", after.shot_data.brewdata.dig("bean", "name") }
  end

  test "creating a shot from a file writes the row, the object and the cache" do
    shot = Shot.from_file(create(:user), File.read("test/files/20210921T085910.shot"))
    shot.save!

    row = ShotInformation.find_by!(shot_id: shot.id)
    after = Shot.find(shot.id)

    assert_equal row.timeframe, after.shot_data.timeframe
    assert_equal row.profile_fields, after.shot_data.profile_fields
    assert_equal row.remote_payload_json, JSON.parse(Zlib.gunzip(cache_entry(after)))
  end

  test "backfill finalize bumps the version without touching updated_at and caches the object" do
    information = create(:shot_information)
    Shot.where(id: information.shot_id).update_all(parser: nil, has_profile: false, information_version: nil, updated_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    ShotInformation.remote_service.delete("shots/#{information.shot_id}")
    Rails.cache.clear
    updated_at = information.shot.reload.updated_at

    ShotInformation.backfill_now

    shot = Shot.find(information.shot_id)
    assert_not_nil shot.information_version
    assert_equal updated_at, shot.updated_at
    assert_equal ShotInformation.download_remote_body(shot.id), cache_entry(shot)
  end

  test "check fix bumps the version, caches the object and leaves ok shots alone" do
    broken = create(:shot_information)
    fine = create(:shot_information)
    Shot.where(id: [broken.shot_id, fine.shot_id]).update_all(information_version: "old", updated_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    ShotInformation.remote_service.upload("shots/#{broken.shot_id}", StringIO.new(Zlib.gzip({"data" => {}}.to_json)))
    Rails.cache.clear
    updated_at = broken.shot.reload.updated_at

    ShotDataCheckJob.perform_now

    shot = Shot.find(broken.shot_id)
    assert_not_equal "old", shot.information_version
    assert_equal updated_at, shot.updated_at
    assert_equal ShotInformation.download_remote_body(shot.id), cache_entry(shot)
    assert_equal [0, 1], shot.shot_data.timeframe
    assert_equal "old", Shot.find(fine.shot_id).information_version
  end

  test "a stale entry under the old version is not served after a write" do
    shot = stored_shot(brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "old"}})
    old_version = shot.information_version
    old_body = ShotInformation.download_remote_body(shot.id)
    information = ShotInformation.find_by!(shot_id: shot.id)
    information.brewdata["g"]["k"] = "new"
    information.save!
    Rails.cache.write(Shot.information_cache_key(shot.id), old_body, version: old_version, compress: false)

    assert_equal "new", Shot.find(shot.id).shot_data.brewdata.dig("g", "k")
  end

  test "a stale entry is not served for a backfilled shot whose version was nil" do
    shot = stored_shot(brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "old"}})
    Shot.where(id: shot.id).update_all(information_version: nil) # rubocop:disable Rails/SkipsModelValidations
    old_body = ShotInformation.download_remote_body(shot.id)
    Rails.cache.write(Shot.information_cache_key(shot.id), old_body, version: "0", compress: false)
    assert_equal "old", Shot.find(shot.id).shot_data.brewdata.dig("g", "k")
    information = ShotInformation.find_by!(shot_id: shot.id)
    information.brewdata["g"]["k"] = "new"
    information.save!
    Rails.cache.write(Shot.information_cache_key(shot.id), old_body, version: "0", compress: false)

    assert_equal "new", Shot.find(shot.id).shot_data.brewdata.dig("g", "k")
  end

  test "a late write of old bytes by a reader that loaded a nil-version shot is never served" do
    shot = stored_shot(brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "old"}})
    Shot.where(id: shot.id).update_all(information_version: nil) # rubocop:disable Rails/SkipsModelValidations
    Rails.cache.clear
    stale = Shot.find(shot.id)
    old_body = ShotInformation.download_remote_body(shot.id)
    information = ShotInformation.find_by!(shot_id: shot.id)
    information.brewdata["g"]["k"] = "new"
    information.save!
    ShotInformation.define_singleton_method(:download_remote_body) { |_| old_body }
    begin
      Rails.cache.delete(Shot.information_cache_key(shot.id))
      assert_equal "old", stale.shot_data.brewdata.dig("g", "k")
    ensure
      ShotInformation.singleton_class.remove_method(:download_remote_body)
    end

    assert_equal "new", Shot.find(shot.id).shot_data.brewdata.dig("g", "k")
  end

  test "preload skips cached shots, downloads the misses and caches them" do
    cached = stored_shot
    missing = stored_shot
    Rails.cache.delete(Shot.information_cache_key(missing.id))
    fresh_cached = Shot.find(cached.id)
    fresh_missing = Shot.find(missing.id)

    downloads = count_shot_data_downloads { Shot.preload_shot_data([fresh_cached, fresh_missing]) }

    assert_equal 1, downloads
    assert_equal [0, 1], fresh_cached.shot_data.timeframe
    assert_equal [0, 1], fresh_missing.shot_data.timeframe
    assert_equal 0, count_shot_data_downloads { Shot.find(missing.id).shot_data }
  end

  test "preload downloads shots at the same time" do
    shots = Array.new(3) { stored_shot }
    Rails.cache.clear
    shots = shots.map { Shot.find(it.id) }

    peak = peak_shot_data_downloads { Shot.preload_shot_data(shots) }

    assert_operator peak, :>, 1
  end

  test "preload does not serve a stale entry under an old version" do
    shot = stored_shot(brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "old"}})
    old_version = shot.information_version
    old_body = ShotInformation.download_remote_body(shot.id)
    information = ShotInformation.find_by!(shot_id: shot.id)
    information.brewdata["g"]["k"] = "new"
    information.save!
    Rails.cache.write(Shot.information_cache_key(shot.id), old_body, version: old_version, compress: false)
    fresh = Shot.find(shot.id)

    downloads = count_shot_data_downloads { Shot.preload_shot_data([fresh]) }

    assert_equal 1, downloads
    assert_equal "new", fresh.shot_data.brewdata.dig("g", "k")
  end

  test "preload only touches the cache from the main thread" do
    shots = Array.new(3) { stored_shot }
    Rails.cache.clear
    shots = shots.map { Shot.find(it.id) }

    threads = track_cache_threads { Shot.preload_shot_data(shots) }

    assert_operator threads.size, :>, 0
    assert_equal [Thread.current], threads.uniq
    shots.each { assert_equal [0, 1], it.shot_data.timeframe }
  end

  test "the delete job removes the cache entry and the object" do
    shot = stored_shot
    assert Rails.cache.exist?(Shot.information_cache_key(shot.id))

    ShotDataDeleteJob.perform_now(shot.id)

    assert_not Rails.cache.exist?(Shot.information_cache_key(shot.id))
    assert_not ShotInformation.remote_service.exist?("shots/#{shot.id}")
  end

  test "beanconqueror? reads the parser column" do
    assert build(:shot, parser: "Parsers::Beanconqueror").beanconqueror?
    assert_not build(:shot, parser: "Parsers::Gaggiuino").beanconqueror?
    assert_not build(:shot).beanconqueror?
  end

  test "reload drops the memoized data" do
    shot = stored_shot
    shot.shot_data
    ShotInformation.upload_remote_body(shot.id, ShotInformation.new(shot:, timeframe: [5, 6], brewdata: {"parser" => "Parsers::DecentTcl"}).remote_body)
    Rails.cache.clear

    assert_equal [5, 6], shot.reload.shot_data.timeframe
  end
end
