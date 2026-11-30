require "test_helper"

class AirtableUploadAllJobTest < ActiveJob::TestCase
  test "does not upload for non-premium users" do
    user = create(:user, :with_airtable, premium_expires_at: nil)
    create(:shot, user:)

    assert_nothing_raised { AirtableUploadAllJob.perform_now(user) }
  end

  test "hands an expired token to the refresh job" do
    user = create(:user, :with_airtable)
    identity = user.identities.find_by(provider: "airtable")
    identity.update!(expires_at: 1.hour.ago)

    assert_enqueued_with(job: Identity::RefreshTokenJob, args: [identity]) do
      AirtableUploadAllJob.perform_now(user)
    end
  end
end
