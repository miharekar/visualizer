require "test_helper"

class Shot::RemoteDataTest < ActiveSupport::TestCase
  def stored(shot)
    JSON.parse(Zlib.gunzip(ShotData.download(shot.id)))
  end

  def stub_service(method, handler)
    service = ShotData.remote_service
    service.define_singleton_method(method, &handler)
    yield
  ensure
    service.singleton_class.remove_method(method)
  end

  test "from_file uploads all five fields on create and sets the shot columns" do
    shot = Shot.from_file(create(:user), File.read("test/files/20210921T085910.shot"))
    data = shot.shot_data

    shot.save!

    assert_equal({"data" => data.data, "timeframe" => data.timeframe, "brewdata" => data.brewdata, "profile_fields" => data.profile_fields, "extra" => data.extra}, stored(shot))
    assert_equal "Parsers::DecentTcl", shot.reload.parser
    assert shot.has_profile
    assert_equal data.timeframe, shot.shot_data.timeframe
    assert_equal data.data, shot.shot_data.data
  end

  test "shot data round trips nil fields" do
    shot = create(:shot, shot_data: ShotData.new)

    assert_equal({"data" => nil, "timeframe" => nil, "brewdata" => nil, "profile_fields" => nil, "extra" => nil}, stored(shot))
    assert_equal "Parsers::DecentTcl", shot.reload.parser
    assert_equal({}, shot.shot_data.brewdata)
  end

  test "parser comes from brewdata and has_profile reflects the profile" do
    shot = create(:shot, shot_data: ShotData.new(brewdata: {"parser" => "Parsers::Gaggiuino"}, profile_fields: {"advanced_shot" => [], "profile_notes" => "n"}))

    assert_equal "Parsers::Gaggiuino", shot.reload.parser
    assert shot.has_profile
  end

  test "assigning new shot data uploads it and persists" do
    shot = create(:shot, shot_data: ShotData.new(brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "1"}}))
    shot = Shot.find(shot.id)

    shot.shot_data = ShotData.new(brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "2"}})
    shot.save!

    assert_equal "2", stored(shot).dig("brewdata", "g", "k")
    assert_equal "2", Shot.find(shot.id).shot_data.brewdata.dig("g", "k")
  end

  test "failed upload rolls back the save" do
    shot = build(:shot, shot_data: ShotData.new)

    stub_service(:upload, proc { |*, **| raise "boom" }) do
      assert_raises(RuntimeError) { shot.save }
    end

    assert_not Shot.exists?(shot.id)
    assert_equal 0, Shot.where(user: shot.user).count
  end

  test "failed upload on update rolls back the columns" do
    shot = create(:shot, shot_data: ShotData.new(brewdata: {"parser" => "Parsers::Gaggiuino"}))
    shot = Shot.find(shot.id)

    shot.shot_data = ShotData.new(brewdata: {"parser" => "Parsers::Beanconqueror"})
    stub_service(:upload, proc { |*, **| raise "boom" }) do
      assert_raises(RuntimeError) { shot.save }
    end

    assert_equal "Parsers::Gaggiuino", Shot.find(shot.id).parser
    assert_equal "Parsers::Gaggiuino", Shot.find(shot.id).shot_data.parser
  end

  test "a fresh read after a create makes no download" do
    shot = create(:shot, :with_shot_data)

    assert_equal 0, count_shot_data_downloads { assert_equal [0, 1], Shot.find(shot.id).shot_data.timeframe }
  end

  test "a fresh read after an in-place brewdata edit makes no download and sees the edit" do
    shot = Shot.find(create(:shot, shot_data: ShotData.new(brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "old"}})).id)
    shot.shot_data.brewdata["g"]["k"] = "new"
    shot.shot_data_will_change!
    shot.save!

    assert_equal 0, count_shot_data_downloads { assert_equal "new", Shot.find(shot.id).shot_data.brewdata.dig("g", "k") }
  end

  test "a fresh read after a re-upload makes no download and sees the new data" do
    user = create(:user)
    content = File.read("test/files/beanconqueror_real.json")
    shot = Shot.from_file(user, content)
    shot.save!
    again = Shot.from_file(user, content.sub('"cost": 10', '"cost": 11'))
    again.save!

    assert_equal shot.id, again.id
    assert_equal 0, count_shot_data_downloads { assert_equal 11, Shot.find(shot.id).shot_data.brewdata.dig("bean", "cost") }
  end

  test "an unrelated update keeps the cache entry" do
    shot = create(:shot, :with_shot_data)
    shot.update!(profile_title: "Changed")

    assert_equal 0, count_shot_data_downloads { Shot.find(shot.id).shot_data }
  end

  test "a cold cache downloads once and then serves from the cache" do
    shot = create(:shot, :with_shot_data)
    Rails.cache.clear

    assert_equal 1, count_shot_data_downloads { Shot.find(shot.id).shot_data }
    assert_equal 0, count_shot_data_downloads { Shot.find(shot.id).shot_data }
  end

  test "the delete job removes the cache entry" do
    shot = create(:shot, :with_shot_data)
    assert Rails.cache.exist?(ShotData.cache_key(shot.id))

    ShotDataDeleteJob.perform_now(shot.id)

    assert_not Rails.cache.exist?(ShotData.cache_key(shot.id))
  end

  test "unchanged save does not upload" do
    shot = Shot.find(create(:shot, :with_shot_data).id)
    calls = 0

    stub_service(:upload, proc { |*, **| calls += 1 }) do
      shot.update!(profile_title: "Changed")
      shot.shot_data
      shot.save!
    end

    assert_equal 0, calls
  end

  test "a second save after a successful save does not upload again" do
    shot = build(:shot, shot_data: ShotData.new)
    shot.save!
    calls = 0

    stub_service(:upload, proc { |*, **| calls += 1 }) { shot.update!(profile_title: "Again") }

    assert_equal 0, calls
  end

  test "shot data is nil without touching storage when parser is nil" do
    shot = create(:shot)

    downloads = count_shot_data_downloads { assert_nil Shot.find(shot.id).shot_data }

    assert_equal 0, downloads
  end

  test "shot data downloads once per record" do
    shot = Shot.find(create(:shot, :with_shot_data).id)
    Rails.cache.clear

    downloads = count_shot_data_downloads { 3.times { shot.shot_data } }

    assert_equal 1, downloads
  end

  test "missing object raises instead of falling back" do
    shot = create(:shot, :with_shot_data)
    ShotData.delete(shot.id)

    assert_raises(ActiveStorage::FileNotFoundError) { Shot.find(shot.id).shot_data }
  end

  test "destroying the shot enqueues the delete job which removes the object" do
    shot = create(:shot, :with_shot_data)
    assert stored(shot)

    assert_enqueued_with(job: ShotDataDeleteJob, args: [shot.id]) { shot.destroy! }
    perform_enqueued_jobs only: ShotDataDeleteJob

    assert_raises(ActiveStorage::FileNotFoundError) { ShotData.download(shot.id) }
  end

  test "a failing delete does not make destroy raise" do
    shot = create(:shot, :with_shot_data)

    stub_service(:delete, proc { |*| raise "r2 down" }) do
      assert_enqueued_with(job: ShotDataDeleteJob, args: [shot.id]) { shot.destroy! }
    end
    assert_not Shot.exists?(shot.id)
  end

  test "delete job is a no-op when the object is already gone" do
    shot = create(:shot, :with_shot_data)

    2.times { ShotDataDeleteJob.perform_now(shot.id) }

    assert_not ShotData.remote_service.exist?("shots/#{shot.id}")
  end

  test "with_shot_data factory trait writes the object" do
    shot = create(:shot, :with_shot_data)

    assert_equal [0, 1], stored(shot)["timeframe"]
    assert_equal "Parsers::DecentTcl", shot.reload.parser
  end

  test "reload drops the memoized data and the pending change" do
    shot = Shot.find(create(:shot, :with_shot_data).id)
    shot.shot_data
    shot.shot_data = ShotData.new(timeframe: [9, 9])
    ShotData.new(shot:, timeframe: [5, 6], brewdata: {"parser" => "Parsers::DecentTcl"}).upload
    calls = 0

    shot.reload
    stub_service(:upload, proc { |*, **| calls += 1 }) { shot.save! }

    assert_equal 0, calls
    assert_equal [5, 6], shot.shot_data.timeframe
  end

  test "an out-of-range number is stored as null instead of failing the upload" do
    content = File.read("test/files/beanconqueror_real.json").sub('"cost": 10', '"cost": 1e400')
    shot = Shot.from_file(create(:user), content)
    assert_equal Float::INFINITY, shot.shot_data.brewdata.dig("bean", "cost")

    assert shot.save
    assert_nil stored(shot).dig("brewdata", "bean", "cost")
    assert_nil Shot.find(shot.id).shot_data.brewdata.dig("bean", "cost")
  end

  test "marking the data changed after an in-place brewdata edit uploads it and moves updated_at" do
    shot = Shot.find(create(:shot, shot_data: ShotData.new(timeframe: [0, 1], brewdata: {"parser" => "Parsers::Gaggiuino", "g" => {"k" => "old", "n" => 5}})).id)
    Shot.where(id: shot.id).update_all(updated_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    shot = Shot.find(shot.id)
    updated_at = shot.updated_at

    shot.shot_data.brewdata["g"]["k"] = "new"
    shot.shot_data_will_change!
    uploads = count_shot_data_uploads { shot.save! }

    assert_equal 1, uploads
    assert_equal({"parser" => "Parsers::Gaggiuino", "g" => {"k" => "new", "n" => 5}}, stored(shot)["brewdata"])
    assert_operator Shot.find(shot.id).updated_at, :>, updated_at
  end

  test "re-uploading an existing shot moves updated_at even when no column changes" do
    user = create(:user)
    content = File.read("test/files/beanconqueror_real.json")
    shot = Shot.from_file(user, content)
    shot.save!
    Shot.where(id: shot.id).update_all(updated_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    updated_at = shot.reload.updated_at

    again = Shot.from_file(user, content)
    assert_equal shot.id, again.id
    again.save!

    assert_operator Shot.find(shot.id).updated_at, :>, updated_at
  end

  test "creating a shot with data does not need an updated_at bump" do
    shot = create(:shot, :with_shot_data)

    assert_equal shot.created_at, shot.updated_at
  end

  test "beanconqueror? reads the parser column" do
    assert build(:shot, parser: "Parsers::Beanconqueror").beanconqueror?
    assert_not build(:shot, parser: "Parsers::Gaggiuino").beanconqueror?
    assert_not build(:shot).beanconqueror?
  end
end
