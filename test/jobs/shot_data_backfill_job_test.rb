require "test_helper"

class ShotDataBackfillJobTest < ActiveJob::TestCase
  def with_batch_size(size)
    original = ShotInformation::Backfill::BATCH_SIZE
    silence_warnings { ShotInformation::Backfill.const_set(:BATCH_SIZE, size) }
    yield
  ensure
    silence_warnings { ShotInformation::Backfill.const_set(:BATCH_SIZE, original) }
  end

  test "chains until every row is backfilled" do
    infos = 3.times.map { create(:shot_information) }
    Shot.where(id: infos.map(&:shot_id)).update_all(parser: nil) # rubocop:disable Rails/SkipsModelValidations

    with_batch_size(1) do
      assert_performed_jobs 4, only: ShotDataBackfillJob do
        ShotDataBackfillJob.perform_later
      end
    end

    assert_equal [], Shot.where(id: infos.map(&:shot_id), parser: nil).ids
  end
end
