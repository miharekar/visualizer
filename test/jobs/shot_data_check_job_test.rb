require "test_helper"

class ShotDataCheckJobTest < ActiveJob::TestCase
  def with_batch_size(size)
    original = ShotInformation::Backfill::BATCH_SIZE
    silence_warnings { ShotInformation::Backfill.const_set(:BATCH_SIZE, size) }
    yield
  ensure
    silence_warnings { ShotInformation::Backfill.const_set(:BATCH_SIZE, original) }
  end

  test "chains until done and carries totals across hops" do
    missing, mismatched, _fine = 3.times.map { create(:shot_information) }
    service = ShotInformation.remote_service
    service.delete("shots/#{missing.shot_id}")
    service.upload("shots/#{mismatched.shot_id}", StringIO.new(Zlib.gzip({"data" => {}}.to_json)))
    io = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(io)

    with_batch_size(1) do
      assert_performed_jobs 4, only: ShotDataCheckJob do
        ShotDataCheckJob.perform_later
      end
    end

    assert_includes io.string, "checked: 3, missing: 1, mismatched: 1, fixed: 2"
  ensure
    Rails.logger = original
  end
end
