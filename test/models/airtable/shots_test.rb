require "test_helper"

module Airtable
  class ShotsTest < ActiveSupport::TestCase
    setup do
      @user = create(:user, :with_airtable, :with_coffee_management)
      @identity = @user.identities.first
      @shot = create(:shot, :with_airtable, user: @user, airtable_id: "rec1")
      perform_enqueued_jobs
    end

    test "it can delete a record" do
      stub = stub_request(:delete, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}/#{@shot.airtable_id}")
        .with(headers: {"Authorization" => "Bearer #{@identity.token}"})
        .to_return(status: 200, body: {deleted: true, id: @shot.airtable_id}.to_json, headers: {})
      delete = Airtable::Shots.new(@user).delete(@shot.airtable_id)
      assert_requested(stub)
      assert delete["deleted"]
      assert_equal @shot.airtable_id, delete["id"]
    end

    test "it can download new data for existing records from airtable" do
      stub_request(:get, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}?filterByFormula=DATETIME_DIFF%28NOW%28%29%2C+LAST_MODIFIED_TIME%28%29%2C+%27minutes%27%29+%3C+60")
        .to_return(File.new("test/files/airtable/download.txt"))

      assert_nil @shot.profile_title
      assert_nil @shot.barista
      assert_nil @shot.bean_brand
      assert_nil @shot.bean_type
      assert_nil @shot.bean_weight
      assert_nil @shot.espresso_enjoyment
      assert_nil @shot.fragrance
      assert_nil @shot.aroma
      assert_nil @shot.flavor
      assert_nil @shot.aftertaste
      assert_nil @shot.acidity
      assert_nil @shot.sweetness
      assert_nil @shot.bitterness
      assert_nil @shot.mouthfeel
      assert_empty(@shot.metadata)

      records = Airtable::Shots.new(@user).download_multiple
      assert_equal 4, records.count
      assert_equal 1, @user.shots.count

      @shot = Shot.find(@shot.id)
      assert_equal "TurboBloom M", @shot.profile_title
      assert_equal "Miha Rekar", @shot.barista
      assert_equal "Beansmith's", @shot.bean_brand
      assert_equal "Genji Challa", @shot.bean_type
      assert_equal "17.0", @shot.bean_weight
      assert_equal 80, @shot.espresso_enjoyment
      assert_nil @shot.fragrance
      assert_equal({"Bean variety" => "Catuai", "Portafilter basket" => "Decent"}, @shot.metadata)
      assert_no_enqueued_jobs only: AirtableUploadRecordJob
    end

    test "it downloads tasting assessment fields from airtable" do
      stub_request(:get, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}?filterByFormula=DATETIME_DIFF%28NOW%28%29%2C+LAST_MODIFIED_TIME%28%29%2C+%27minutes%27%29+%3C+60")
        .to_return(
          status: 200,
          body: {
            records: [{
              id: @shot.airtable_id,
              fields: {
                "ID" => @shot.id,
                "Fragrance" => 10,
                "Aroma" => 9,
                "Flavor" => 12,
                "Aftertaste" => 11,
                "Acidity" => 7,
                "Bitterness" => 6,
                "Sweetness" => 8,
                "Mouthfeel" => 13
              }
            }]
          }.to_json
        )

      assert_no_enqueued_jobs only: AirtableUploadRecordJob do
        Airtable::Shots.new(@user).download_multiple
      end
      @shot.reload

      assert_equal 10, @shot.fragrance
      assert_equal 9, @shot.aroma
      assert_equal 12, @shot.flavor
      assert_equal 11, @shot.aftertaste
      assert_equal 7, @shot.acidity
      assert_equal 8, @shot.sweetness
      assert_equal 6, @shot.bitterness
      assert_equal 13, @shot.mouthfeel
    end

    test "it downloads coffee bag relationship from airtable when coffee management is enabled" do
      roaster = create(:roaster, user: @user)
      coffee_bag = create(:coffee_bag, roaster:, airtable_id: "recBag1")

      stub_request(:get, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}?filterByFormula=DATETIME_DIFF%28NOW%28%29%2C+LAST_MODIFIED_TIME%28%29%2C+%27minutes%27%29+%3C+60")
        .to_return(
          status: 200,
          body: {
            records: [{
              id: @shot.airtable_id,
              fields: {
                "ID" => @shot.id,
                "Coffee Bag" => ["recBag1"]
              }
            }]
          }.to_json
        )

      assert_nil @shot.coffee_bag_id
      assert_enqueued_with(job: AirtableUploadRecordJob, args: [@shot], queue: "default") do
        Airtable::Shots.new(@user).download_multiple
      end
      assert_equal coffee_bag.id, @shot.reload.coffee_bag_id
    end

    test "it clears coffee bag relationship when empty in airtable" do
      roaster = create(:roaster, user: @user)
      coffee_bag = create(:coffee_bag, roaster:, airtable_id: "recBag1")
      @shot.update!(coffee_bag:)

      stub_request(:get, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}?filterByFormula=DATETIME_DIFF%28NOW%28%29%2C+LAST_MODIFIED_TIME%28%29%2C+%27minutes%27%29+%3C+60")
        .to_return(
          status: 200,
          body: {
            records: [{
              id: @shot.airtable_id,
              fields: {
                "ID" => @shot.id,
                "Coffee Bag" => []
              }
            }]
          }.to_json
        )

      assert_equal coffee_bag.id, @shot.coffee_bag_id
      assert_enqueued_with(job: AirtableUploadRecordJob, args: [@shot], queue: "default") do
        Airtable::Shots.new(@user).download_multiple
      end
      assert_nil @shot.reload.coffee_bag_id
    end

    test "it does not enqueue upload job when coffee bag data is not changed" do
      roaster = create(:roaster, user: @user)
      coffee_bag = create(:coffee_bag, roaster:, airtable_id: "recBag1")
      @shot.update(coffee_bag:)

      stub_request(:get, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}?filterByFormula=DATETIME_DIFF%28NOW%28%29%2C+LAST_MODIFIED_TIME%28%29%2C+%27minutes%27%29+%3C+60")
        .to_return(
          status: 200,
          body: {
            records: [{
              id: @shot.airtable_id,
              fields: {
                "ID" => @shot.id,
                "Bean brand" => "Old Brand",
                "Bean type" => "Old Type",
                "Coffee Bag" => ["recBag1"]
              }
            }]
          }.to_json
        )

      assert_no_enqueued_jobs(only: AirtableUploadRecordJob) do
        Airtable::Shots.new(@user).download_multiple
      end
      @shot.reload
      assert_equal coffee_bag.id, @shot.coffee_bag_id
      assert_equal "Old Brand", @shot.bean_brand
      assert_equal "Old Type", @shot.bean_type
    end

    test "it uploads changes to airtable after shot save" do
      Shot.find(@shot.id).update(espresso_enjoyment: 80)
      assert_enqueued_with(job: AirtableUploadRecordJob, args: [@shot], queue: "default")

      stub = stub_request(:patch, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}/#{@shot.airtable_id}")
        .with(headers: {"Authorization" => "Bearer #{@identity.token}", "Content-Type" => "application/json"})
        .to_return(status: 200, body: {id: @shot.airtable_id}.to_json, headers: {})

      perform_enqueued_jobs
      assert_requested(stub)
    end

    test "it uploads tasting assessment fields to airtable" do
      Shot.find(@shot.id).update!(fragrance: 10, aroma: 9, flavor: 12, aftertaste: 11, acidity: 7, bitterness: 6, sweetness: 8, mouthfeel: 13)
      assert_enqueued_with(job: AirtableUploadRecordJob, args: [@shot], queue: "default")

      stub = stub_request(:patch, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}/#{@shot.airtable_id}")
        .with(headers: {"Authorization" => "Bearer #{@identity.token}", "Content-Type" => "application/json"}) do
          body = JSON.parse(it.body)
          assert_equal 10, body["fields"]["Fragrance"]
          assert_equal 9, body["fields"]["Aroma"]
          assert_equal 12, body["fields"]["Flavor"]
          assert_equal 11, body["fields"]["Aftertaste"]
          assert_equal 7, body["fields"]["Acidity"]
          assert_equal 6, body["fields"]["Bitterness"]
          assert_equal 8, body["fields"]["Sweetness"]
          assert_equal 13, body["fields"]["Mouthfeel"]
        end.to_return(status: 200, body: {id: @shot.airtable_id}.to_json)

      perform_enqueued_jobs
      assert_requested(stub)
    end

    test "it uploads quality assessment fields to airtable" do
      Shot.find(@shot.id).update!(fragrance_quality: 7, overall_quality: 8)
      assert_enqueued_with(job: AirtableUploadRecordJob, args: [@shot], queue: "default")

      stub = stub_request(:patch, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}/#{@shot.airtable_id}")
        .with(headers: {"Authorization" => "Bearer #{@identity.token}", "Content-Type" => "application/json"}) do
          body = JSON.parse(it.body)
          assert_equal 7, body["fields"]["Fragrance quality"]
          assert_equal 8, body["fields"]["Overall quality"]
        end.to_return(status: 200, body: {id: @shot.airtable_id}.to_json)

      perform_enqueued_jobs
      assert_requested(stub)
    end

    test "it uploads notes as plain text" do
      @shot.update!(bean_notes: "<p><strong>Sweet</strong><br>Floral</p>")

      fields = Airtable::Shots.new(@user).__send__(:prepare_record, @shot)[:fields]

      assert_equal "Sweet\nFloral", fields["Bean notes"]
    end

    test "it does not download notes from airtable" do
      @shot.update!(bean_notes: "<p>Local notes</p>")
      record = {"fields" => {"Bean notes" => "Remote notes"}}

      Airtable::Shots.new(@user).__send__(:update_local_record, @shot, record, Time.current)

      assert_equal "Local notes", @shot.reload.bean_notes.to_plain_text
    end

    test "it uploads a new record to airtable" do
      shot_id = "e5b3a587-809a-444a-bb27-e2f5bdbeacbe"
      sync = Airtable::Shots.new(@user)
      shot = @user.shots.create!(id: shot_id, public: false, espresso_enjoyment: 80, start_time: "2023-05-05T15:50:44.093Z", shot_data: ShotData.new(timeframe: ["1"], data: {weight: []}), sha: "123")
      assert_enqueued_with(job: AirtableUploadRecordJob, args: [shot], queue: "default")

      stub = stub_request(:patch, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}")
        .with(
          headers: {"Authorization" => "Bearer #{@identity.token}", "Content-Type" => "application/json"},
          body: {performUpsert: {fieldsToMergeOn: ["ID"]}, records: [sync.__send__(:prepare_record, shot)]}
        )
        .to_return(File.new("test/files/airtable/upload.txt"))
      perform_enqueued_jobs
      assert_requested(stub)
      shot.reload
      assert_equal "receheiFe9F63F8EG", shot.airtable_id
    end

    test "it reuploads the shot when its airtable record is not found" do
      stub_request(:patch, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}/#{@shot.airtable_id}")
        .to_return(status: 403, body: {error: {type: "INVALID_PERMISSIONS_OR_MODEL_NOT_FOUND", message: "Invalid permissions, or the requested model was not found."}}.to_json)
      stub = stub_request(:patch, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}")
        .to_return(status: 200, body: {records: [{id: "recNew", fields: {"ID" => @shot.id}}]}.to_json)

      Airtable::Shots.new(@user).upload(@shot)

      assert_requested(stub)
      assert_equal "recNew", @shot.reload.airtable_id
    end

    test "it finds the shots table again when the stored one is gone" do
      base_id = @identity.airtable_info.base_id
      fields = @identity.airtable_info.tables["Shots"]["fields"]
      stub_request(:patch, "https://api.airtable.com/v0/#{base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}")
        .to_return(status: 404, body: {error: {type: "INVALID_PERMISSIONS_OR_MODEL_NOT_FOUND", message: "Invalid permissions, or the requested model was not found."}}.to_json)
      stub_request(:get, "https://api.airtable.com/v0/meta/bases/#{base_id}/tables")
        .to_return(status: 200, body: {tables: [{id: "tblNewShots", name: "Shots", fields:}]}.to_json)
      stub = stub_request(:patch, "https://api.airtable.com/v0/#{base_id}/tblNewShots")
        .to_return(status: 200, body: {records: [{id: "recNew", fields: {"ID" => @shot.id}}]}.to_json)

      Airtable::Shots.new(@user).upload_multiple(@user.shots)

      assert_requested(stub)
      assert_equal "tblNewShots", @identity.airtable_info.reload.tables["Shots"]["id"]
      assert_equal "recNew", @shot.reload.airtable_id
    end

    test "it does not upload the shot when its coffee bag fails to upload" do
      roaster = create(:roaster, user: @user, airtable_id: "recRoaster")
      @shot.update!(coffee_bag: create(:coffee_bag, roaster:))
      stub_request(:patch, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Coffee Bags"]["id"]}")
        .to_return(status: 422, body: {error: {type: "INVALID_VALUE_FOR_COLUMN", message: "Invalid"}}.to_json)
      shot_stub = stub_request(:patch, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}/#{@shot.airtable_id}")

      assert_raises(Airtable::DataError) { Airtable::Shots.new(@user).upload(@shot) }
      assert_not_requested(shot_stub)
    end

    test "a deleted roaster queues cleanup without sending a null coffee bag link" do
      roaster = create(:roaster, user: @user, airtable_id: "rec12345678901234")
      @shot.update!(coffee_bag: create(:coffee_bag, roaster:))
      info = @identity.airtable_info
      stub_request(:patch, "https://api.airtable.com/v0/#{info.base_id}/#{info.tables["Coffee Bags"]["id"]}")
        .to_return(status: 422, body: {error: {type: "ROW_DOES_NOT_EXIST", message: "Could not find record \"#{roaster.airtable_id}\""}}.to_json)
      shot_stub = stub_request(:patch, "https://api.airtable.com/v0/#{info.base_id}/#{info.tables["Shots"]["id"]}/#{@shot.airtable_id}")

      assert_enqueued_with(job: AirtableCleanupJob, args: [@user, [roaster.airtable_id]]) do
        assert_enqueued_with(job: AirtableUploadRecordJob, args: [@shot]) do
          AirtableUploadRecordJob.perform_now(@shot)
        end
      end
      assert_not_requested(shot_stub)
    end

    test "it deletes in airtable after destroy" do
      perform_enqueued_jobs

      @shot.destroy
      assert_enqueued_with(job: AirtableDeleteRecordJob, args: [Airtable::Shots, @user, "rec1"], queue: "default")

      stub = stub_request(:delete, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}/#{@shot.airtable_id}")
        .with(headers: {"Authorization" => "Bearer #{@identity.token}", "Content-Type" => "application/json"})
        .to_return(status: 200, body: {id: @shot.airtable_id}.to_json, headers: {})

      perform_enqueued_jobs
      assert_requested(stub)
    end

    test "it raises error when no identity is present" do
      user = create(:user)
      error = assert_raise(StandardError) { Airtable::Shots.new(user) }
      assert_equal "Airtable identity not found for User##{user.id}", error.message
    end

    test "it downloads tags from airtable" do
      stub_request(:get, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}?filterByFormula=DATETIME_DIFF%28NOW%28%29%2C+LAST_MODIFIED_TIME%28%29%2C+%27minutes%27%29+%3C+60")
        .to_return(
          status: 200,
          body: {
            records: [{
              id: @shot.airtable_id,
              fields: {
                "Tags" => ["Light Roast", "Ethiopia"],
                "ID" => @shot.id
              }
            }]
          }.to_json
        )

      assert_equal 0, @shot.tags.count
      Airtable::Shots.new(@user).download_multiple
      @shot.reload

      assert_equal ["ethiopia", "light roast"], @shot.tags.order(:name).pluck(:name)
    end

    test "it uploads tags to airtable" do
      Shot.find(@shot.id).update(tag_list: "best,TaGs")
      assert_enqueued_with(job: AirtableUploadRecordJob, args: [@shot], queue: "default")

      stub = stub_request(:patch, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}/#{@shot.airtable_id}")
        .with(headers: {"Authorization" => "Bearer #{@identity.token}", "Content-Type" => "application/json"}) do
          body = JSON.parse(it.body)
          assert_equal %w[best tags], body["fields"]["Tags"]
          assert body["typecast"]
        end.to_return(status: 200, body: {id: @shot.airtable_id}.to_json)

      perform_enqueued_jobs
      assert_requested(stub)
    end

    test "it removes tags when they are removed from airtable" do
      @shot.update!(tag_list: "Light Roast, Ethiopia")
      assert_equal ["ethiopia", "light roast"], @shot.tags.order(:name).pluck(:name)

      stub_request(:get, "https://api.airtable.com/v0/#{@identity.airtable_info.base_id}/#{@identity.airtable_info.tables["Shots"]["id"]}?filterByFormula=DATETIME_DIFF%28NOW%28%29%2C+LAST_MODIFIED_TIME%28%29%2C+%27minutes%27%29+%3C+60")
        .to_return(
          status: 200,
          body: {
            records: [{
              id: @shot.airtable_id,
              fields: {
                "Tags" => ["Light Roast"],
                "ID" => @shot.id
              }
            }]
          }.to_json
        )

      Airtable::Shots.new(@user).download_multiple
      @shot.reload

      assert_equal ["light roast"], @shot.tags.pluck(:name)
    end
  end
end
