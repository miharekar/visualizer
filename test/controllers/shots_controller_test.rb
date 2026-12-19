require "test_helper"

class ShotsControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    host! "example.com"
    @user = create(:user, :premium)
    @shot = create(:shot, user: @user)
    sign_in(@user)
  end

  test "index shows the Extracted 2026 banner to a user with a 2026 shot" do
    user = create(:user)
    create(:shot, user:, start_time: Time.utc(2026, 3, 1))
    sign_in(user)

    get shots_url

    assert_response :success
    assert_select "a[href='/yearly_brew/2026']", text: /Get your cards/
    assert_select "a[href='/yearly_brew/2026']", text: /Extracted/
  end

  test "index has no Extracted banner when all shots are from 2025" do
    user = create(:user)
    create(:shot, user:, start_time: Time.utc(2025, 12, 31, 23, 59))
    sign_in(user)

    get shots_url

    assert_response :success
    assert_select "a[href='/yearly_brew/2026']", count: 0
  end

  test "index banner follows the UTC year boundaries" do
    user = create(:user)
    create(:shot, user:, start_time: Time.utc(2027, 1, 1))
    sign_in(user)

    get shots_url

    assert_select "a[href='/yearly_brew/2026']", count: 0
  end

  test "index directs JSON requests to the API documentation" do
    get shots_url(format: :json)

    assert_response :not_acceptable
    assert_equal "application/json", response.media_type
    assert_equal({
      "error" => "This is not an API endpoint.",
      "api_docs" => "https://apidocs.visualizer.coffee"
    }, response.parsed_body)
  end

  test "index shows the payment banner only when the payment is past due" do
    get shots_url
    assert_select "a[href=?]", manage_premium_index_path, text: /Manage Subscription/, count: 0

    @user.update!(subscription_status: "past_due", premium_expires_at: 1.day.from_now)
    get shots_url

    assert_select "a[href=?]", manage_premium_index_path, text: /Manage Subscription/ do
      assert_select "span", text: /Manage Subscription/
    end
    assert_includes response.body, "Your last Premium payment didn't go through."
  end

  test "a past due user whose grace period is over sees neither the banner nor the payment failed line" do
    @user.update!(subscription_status: "past_due", premium_expires_at: 15.days.ago)

    get shots_url

    assert_not_includes response.body, "Your last Premium payment didn't go through."
    assert_not_includes response.body, "Payment failed"
    assert_match(/Premium ended /, response.body)
  end

  test "header shows the subscription status line" do
    @user.update!(subscription_status: "active", premium_expires_at: Date.new(2027, 1, 15).in_time_zone.change(hour: 12))

    get shots_url

    assert_includes response.body, "Premium · renews January 15, 2027"
  end

  test "index renders Turbo Stream pagination" do
    get shots_url(format: :turbo_stream, before: Paginatable.encrypt_time(1.day.from_now), before_id: SecureRandom.uuid)

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action='append'][target='shots']"
  end

  test "show directs JSON requests to the API documentation" do
    get shot_url(@shot, format: :json)

    assert_response :not_acceptable
    assert_equal "application/json", response.media_type
    assert_equal({
      "error" => "This is not an API endpoint.",
      "api_docs" => "https://apidocs.visualizer.coffee"
    }, response.parsed_body)
  end

  test "show accepts wildcard format" do
    @shot.update!(duration: 30)

    get shot_url(@shot), headers: {"Accept" => "*/*"}

    assert_response :success
    assert_equal "text/html", response.media_type
  end

  test "rich notes use Lexxy and persist HTML" do
    @shot.update!(bean_notes: "<p><strong>Before</strong></p>")

    get edit_shot_url(@shot)

    assert_response :success
    assert_select "lexxy-editor[name='shot[bean_notes]']"
    assert_select "[data-controller='autocomplete'][data-action='autocomplete.change->canonical-selector#autocompleted']"
    assert_includes response.body, "&lt;strong&gt;Before&lt;/strong&gt;"

    patch shot_url(@shot), params: {shot: {
      bean_notes: "<p><strong>Chocolate</strong></p>",
      espresso_notes: "<p>Balanced</p>",
      private_notes: "<p>Grind finer</p>"
    }}

    assert_redirected_to shot_url(@shot)
    assert_equal "<p><strong>Chocolate</strong></p>", @shot.reload.rich_text_html(:bean_notes)
    assert_equal "<p>Balanced</p>", @shot.rich_text_html(:espresso_notes)
  end

  test "show renders the quality chart and CVA score" do
    @shot.update!(fragrance_quality: 7, aroma_quality: 7, flavor_quality: 8, aftertaste_quality: 6, acidity_quality: 7, sweetness_quality: 8, mouthfeel_quality: 6, overall_quality: 7)

    get shot_url(@shot)

    assert_response :success
    assert_select "[data-tasting-assessment-chart-max-value='9']"
    assert_select "p", text: /CVA score\s+89.50/
  end

  test "show has no quality chart without quality ratings" do
    @shot.update!(fragrance: 8)

    get shot_url(@shot)

    assert_response :success
    assert_select "[data-tasting-assessment-chart-max-value='15']"
    assert_select "[data-tasting-assessment-chart-max-value='9']", count: 0
  end

  test "compare lists intensity and quality changes" do
    @shot.update!(fragrance: 6, overall_quality: 5)
    comparison = create(:shot, user: @user, fragrance: 9, overall_quality: 7)

    get "/shots/#{@shot.id}/compare/#{comparison.id}"

    assert_response :success
    assert_select "td", text: "Fragrance intensity (0–15)"
    assert_select "td", text: "Overall quality (1–9)"
    assert_select "td", text: "+3"
    assert_select "td", text: "+2"
  end

  test "edit form has a slider for each quality rating" do
    get edit_shot_url(@shot)

    assert_response :success
    Shot::QUALITY_ASSESSMENT_ATTRIBUTES.each { assert_select "input[type=range][name='shot[#{it}]'][max='9']" }
  end

  test "update saves quality ratings and treats zero as not rated" do
    @shot.update!(aroma_quality: 4)

    patch shot_url(@shot), params: {shot: {fragrance_quality: "8", aroma_quality: "0"}}

    assert_redirected_to shot_url(@shot)
    assert_equal 8, @shot.reload.fragrance_quality
    assert_nil @shot.aroma_quality
  end

  test "manual shots can be compared without charts" do
    comparison = create(:shot, user: @user, bean_weight: "18", duration: 30)
    get "/shots/#{@shot.id}/compare/#{comparison.id}"
    assert_response :success
    assert_select "#shot-chart", count: 0
    assert_select "#compare-range", count: 0
    assert_includes response.body, "Comparison"
  end

  test "show offers the profile download only for a shot with a profile" do
    with_profile = create(:shot, :with_shot_data, user: @user, duration: 30, shot_data: ShotData.new(data: {"espresso_weight" => [0, 1]}, timeframe: [0, 1], profile_fields: {"label" => "Foo"}))
    without_profile = create(:shot, :with_shot_data, user: @user, duration: 30)

    get shot_url(with_profile)
    assert_select "a[title='Download this profile'][href=?]", shot_profile_path(with_profile)

    get shot_url(without_profile)
    assert_select "a[title='Download this profile']", count: 0
  end

  test "show renders shot details without chart when shot data has no chartable points" do
    shot = create(:shot, :with_shot_data, user: @user, profile_title: "No Chart Shot", shot_data: ShotData.new(data: {}, timeframe: []))

    get shot_url(shot)

    assert_response :success
    assert_includes response.body, "No Chart Shot"
    assert_select "#shot-chart", count: 0
  end

  test "shot links survive owner deletion without relating shots from other deleted users" do
    owner = create(:user)
    shot = create(:shot, user: owner)
    other_owner = create(:user)
    other = create(:shot, user: other_owner)
    owner.destroy!
    other_owner.destroy!

    assert_equal [shot], shot.reload.related_shots
    assert_nil other.reload.user_id

    get shot_url(shot)
    assert_response :success
  end

  test "profile download links show only for signed-in viewers" do
    shot = create(:shot, :with_shot_data, user: @user, public: true, duration: 30, shot_data: ShotData.new(data: {"espresso_weight" => [0, 1]}, timeframe: [0, 1], profile_fields: {"label" => "Foo"}), has_profile: true)

    get shot_url(shot)
    assert_select "a[title='Download CSV profile']"
    assert_select "a[title='Download this profile']"

    delete session_url
    get shot_url(shot)
    assert_response :success
    assert_select "a[title='Download CSV profile']", count: 0
    assert_select "a[title='Download this profile']", count: 0
  end

  test "signed-out visitors cannot create share codes" do
    shot = create(:shot, :with_shot_data, user: @user, public: true, duration: 30, shot_data: ShotData.new(data: {"espresso_weight" => [0, 1]}, timeframe: [0, 1], profile_fields: {"label" => "Foo"}), has_profile: true)
    beanconqueror = create(:shot, user: @user, public: true, parser: "beanconqueror")
    delete session_url

    assert_no_difference "SharedShot.count" do
      get share_shot_url(shot)
      assert_redirected_to new_session_url
      get beanconqueror_shot_url(beanconqueror)
      assert_redirected_to new_session_url
      get shot_url(shot)
    end
    assert_select "[data-controller='share-shot']", count: 0
    assert_select "a[title='Open this shot in Beanconqueror']", count: 0
  end

  test "signed-in free and premium users still create share codes" do
    shot = create(:shot, user: @user, public: true, parser: "beanconqueror")

    [create(:user), @user].each do |user|
      sign_in(user)
      assert_difference "SharedShot.count", 1 do
        get share_shot_url(shot)
        assert_response :success
      end
      assert_equal SharedShot.order(:created_at).last.code, response.parsed_body["code"]
      assert_difference "SharedShot.count", 0 do
        get beanconqueror_shot_url(shot)
        assert_response :redirect
        assert_match %r{\Ahttps://beanconqueror\.com\?visualizerShare=}, response.location
      end
    end
  end

  test "compare renders the copy URL button for signed-in and signed-out viewers" do
    comparison = create(:shot, user: @user, duration: 30)
    url = "#{shot_url(@shot)}/compare/#{comparison.id}"

    get url
    assert_select "[data-controller='clipboard'] input[value='#{url}']"

    delete session_url
    get url
    assert_redirected_to new_session_url
  end

  test "show renders the copy URL button for every viewer" do
    public_shot = create(:shot, user: create(:user, :public), public: true)
    private_shot = create(:shot, user: create(:user), public: true)

    assert_copy_url = lambda do |shot|
      get shot_url(shot)
      assert_response :success
      assert_select "[data-controller='clipboard'] input[value='#{shot_url(shot)}']", count: 1
      assert_select "#clipboard-success", count: 1
    end

    [@shot, public_shot, private_shot].each(&assert_copy_url)

    delete session_url
    [public_shot, private_shot].each(&assert_copy_url)
  end

  test "edit and delete stay owner-only" do
    other_shot = create(:shot, user: create(:user), public: true)

    get shot_url(@shot)
    assert_select "a[href='#{edit_shot_path(@shot)}']"
    assert_select "form[action='#{shot_path(@shot)}'] input[name='_method'][value='delete']"

    get shot_url(other_shot)
    assert_select "a[href='#{edit_shot_path(other_shot)}']", count: 0
    assert_select "form[action='#{shot_path(other_shot)}']", count: 0
  end

  test "compare select lists the viewer's shots, not the owner's" do
    owner = create(:user)
    owner_shot = create(:shot, user: owner)
    other_owner_shot = create(:shot, user: owner)

    get shot_url(owner_shot)

    assert_response :success
    assert_select "select[data-action='related-shots#compare'] option[value='#{@shot.id}']"
    assert_select "option[value='#{other_owner_shot.id}']", count: 0
  end

  test "related shots hide times from other viewers of users who hide them" do
    owner = create(:user, :public, hide_shot_times: true)
    owner_shot = create(:shot, user: owner, public: true, profile_title: "Owner shot")
    create(:shot, user: owner, public: true, profile_title: "Earlier shot", start_time: Time.utc(2020, 1, 2, 3, 4))

    get shot_url(owner_shot)

    assert_response :success
    assert_select "select[data-action='related-shots#goTo'] option", text: "Earlier shot"
    assert_no_match(/2020/, css_select("select[data-action='related-shots#goTo']").to_s)

    sign_in(owner)
    get shot_url(owner_shot)

    assert_select "select[data-action='related-shots#goTo'] option", text: /Earlier shot @ .*2020/
  end

  test "new renders the shared manual form" do
    get "/shots/new"

    assert_response :success
    assert_select "form[action='#{shots_path}']"
    assert_select "input[name='shot[start_time]'][required]"
    assert_select "input[name='shot[duration]']"
    assert_select "lexxy-editor[name='shot[espresso_notes]']"
  end

  test "manual create uses server identity and user visibility" do
    @user.update!(public: true, name: "Barista", timezone: "Europe/Ljubljana")
    assert_difference "Shot.count" do
      post shots_url, params: {shot: {start_time: "2026-01-12T10:30:00", duration: "28.5", espresso_enjoyment: "85", profile_title: "Manual", tag_list: "morning", sha: "untrusted", user_id: SecureRandom.uuid, public: false}}
    end

    shot = @user.shots.order(:created_at).last
    assert_response :see_other
    assert_redirected_to shot_url(shot)
    assert shot.manual?
    assert shot.public?
    assert_match(/\Amanual:[0-9a-f-]{36}\z/, shot.sha)
    assert_equal Time.utc(2026, 1, 12, 9, 30), shot.start_time
    assert_equal 28.5, shot.duration
    assert_equal "morning", shot.tag_list
  end

  test "invalid manual create retains form values without persisting tags" do
    assert_no_difference ["Shot.count", "Tag.count", "ShotTag.count"] do
      post shots_url, params: {shot: {start_time: "", duration: "-1", espresso_enjoyment: "101", profile_title: "Keep me", tag_list: "unsaved"}}
    end

    assert_response :unprocessable_content
    assert_select ".text-red-600", text: /Start time/
    assert_select "input[name='shot[profile_title]'][value='Keep me']"
    assert_select "input[name='shot[tag_list]'][value='unsaved']"
  end

  test "manual form rejects nonfinite durations and invalid scores" do
    %w[NaN Infinity 1e999 nope].each do |duration|
      assert_no_difference "Shot.count" do
        post shots_url, params: {shot: {duration:}}
      end
      assert_response :unprocessable_content
    end
    ["-1", "101", "2.5", "NaN"].each do |score|
      assert_no_difference "Shot.count" do
        post shots_url, params: {shot: {espresso_enjoyment: score}}
      end
      assert_response :unprocessable_content
    end
  end

  test "failed edit renders dependencies and rolls back tag assignment" do
    @shot.update!(tag_list: "original")
    assert_no_difference ["Tag.count", "ShotTag.count"] do
      patch shot_url(@shot), params: {shot: {start_time: "", profile_title: "Retained", tag_list: "replacement"}}
    end

    assert_response :unprocessable_content
    assert_select "input[name='shot[profile_title]'][value='Retained']"
    assert_select "input[name='shot[tag_list]'][value='replacement']"
    assert_equal "original", @shot.reload.tag_list
    assert_not_equal "Retained", @shot.profile_title
  end

  test "manual edit allows untouched legacy numeric values" do
    @shot.update!(espresso_enjoyment: 101, duration: -1)
    patch shot_url(@shot), params: {shot: {profile_title: "Unrelated edit"}}
    assert_response :see_other
    assert_equal "Unrelated edit", @shot.reload.profile_title
    assert_equal 101, @shot.espresso_enjoyment
    assert_equal(-1, @shot.duration)
  end

  test "manual edit accepts date and duration but imported edit protects them" do
    patch shot_url(@shot), params: {shot: {start_time: "2025-01-01T12:00:00Z", duration: "32"}}
    assert_response :see_other
    assert_equal Time.utc(2025, 1, 1, 12), @shot.reload.start_time
    assert_equal 32, @shot.duration

    imported = create(:shot, :with_shot_data, user: @user, duration: 25)
    original_time = imported.reload.start_time
    get edit_shot_url(imported)
    assert_response :success
    assert_select "input[name='shot[start_time]']", count: 0
    assert_select "input[name='shot[duration]']", count: 0
    patch shot_url(imported), params: {shot: {start_time: "2025-01-01T12:00:00Z", duration: "32", profile_title: "Allowed"}}
    assert_response :see_other
    assert_equal original_time, imported.reload.start_time
    assert_equal 25, imported.duration
    assert_equal "Allowed", imported.profile_title
  end

  def shot_updates
    updates = []
    callback = ->(*, payload) { updates << payload[:sql] if payload[:sql].start_with?('UPDATE "shots"') }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
    updates
  end

  test "failed imported edit keeps submitted brewdata including blank values" do
    imported = create(:shot, :with_shot_data, user: @user, shot_data: ShotData.new(brewdata: {"parser" => "Parsers::Beanconqueror", "settings" => {"temperature" => "93", "pressure" => "9"}}))
    patch shot_url(imported), params: {shot: {espresso_enjoyment: "101", brewdata: {"settings/temperature" => "94", "settings/pressure" => ""}}}
    assert_response :unprocessable_content
    assert_select "input[name='shot[brewdata][settings/temperature]'][value='94']"
    assert_select "input[name='shot[brewdata][settings/pressure]'][value='']"
    assert_equal "93", imported.reload.shot_data.brewdata.dig("settings", "temperature")
    assert_equal "9", imported.shot_data.brewdata.dig("settings", "pressure")
  end

  test "non-beanconqueror edit does not download shot data" do
    imported = create(:shot, :with_shot_data, user: @user, shot_data: ShotData.new(timeframe: [0, 1], brewdata: {"parser" => "Parsers::DecentTcl"}))

    downloads = count_shot_data_downloads do
      get edit_shot_url(imported)
      assert_response :success
    end

    assert_equal 0, downloads
  end

  def stored_brewdata(shot)
    JSON.parse(Zlib.gunzip(ShotData.download(shot.id)))["brewdata"]
  end

  test "imported edit uploads the object once with the new value, keeps other types and moves updated_at" do
    imported = create(:shot, :with_shot_data, user: @user, profile_title: "Title", shot_data: ShotData.new(brewdata: {"settings" => {"temperature" => "93", "pressure" => 9}}))
    Shot.where(id: imported.id).update_all(updated_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    updated_at = Shot.find(imported.id).updated_at

    uploads = count_shot_data_uploads do
      patch shot_url(imported), params: {shot: {profile_title: "Title", brewdata: {"settings/temperature" => "94"}}}
      assert_response :see_other
    end

    after = Shot.find(imported.id)
    assert_equal 1, uploads
    assert_equal({"settings" => {"temperature" => "94", "pressure" => 9}}, stored_brewdata(after))
    assert_operator after.updated_at, :>, updated_at
  end

  test "imported edit without brewdata changes does not upload or download" do
    imported = create(:shot, :with_shot_data, user: @user, shot_data: ShotData.new(brewdata: {"settings" => {"temperature" => "93"}}))

    downloads = count_shot_data_downloads do
      patch shot_url(imported), params: {shot: {profile_title: "Edited"}}
      assert_response :see_other
    end

    assert_equal 0, downloads
  end

  test "unchanged edit form round trip makes no upload and no UPDATE" do
    shot = Shot.from_file(@user, Rails.root.join("test/files/beanconqueror_real.json").read)
    shot.save!
    shot.update_column(:updated_at, 1.hour.ago) # rubocop:disable Rails/SkipsModelValidations
    shot = Shot.find(shot.id)
    object = ShotData.download(shot.id)
    updated_at = shot.updated_at

    get edit_shot_url(shot)
    inputs = css_select("input[name^='shot[brewdata]']").to_h { [it["name"][/\[brewdata\]\[(.+)\]\z/, 1], it["value"]] }
    assert_operator inputs.size, :>, 5

    uploads = count_shot_data_uploads do
      updates = shot_updates { patch shot_url(shot), params: {shot: {profile_title: shot.profile_title, brewdata: inputs}} }
      assert_response :see_other
      assert_empty updates
    end

    assert_equal 0, uploads
    assert_equal object, ShotData.download(shot.id)
    assert_equal updated_at, Shot.find(shot.id).updated_at
  end

  test "changing one brewdata value uploads once, keeps untouched types and shows everywhere" do
    shot = Shot.from_file(@user, Rails.root.join("test/files/beanconqueror_real.json").read)
    shot.public = true
    shot.save!
    shot = Shot.find(shot.id)
    original = stored_brewdata(shot)
    assert_equal 10, original.dig("bean", "cost")
    assert_equal true, original.dig("bean", "decaffeinated")

    get edit_shot_url(shot)
    inputs = css_select("input[name^='shot[brewdata]']").to_h { [it["name"][/\[brewdata\]\[(.+)\]\z/, 1], it["value"]] }
    inputs["bean/name"] = "Edited name"

    uploads = count_shot_data_uploads do
      patch shot_url(shot), params: {shot: {profile_title: shot.profile_title, brewdata: inputs}}
      assert_response :see_other
    end

    assert_equal 1, uploads
    assert_equal original.deep_merge("bean" => {"name" => "Edited name"}), stored_brewdata(shot)
    get shot_url(shot)
    assert_select "td", text: "Edited name"
    get edit_shot_url(shot)
    assert_select "input[name='shot[brewdata][bean/name]'][value='Edited name']"
    get api_shot_url(shot, format: :json), headers: {"HTTP_AUTHORIZATION" => ActionController::HttpAuthentication::Basic.encode_credentials(@user.email, "password")}
    assert_equal "Edited name", response.parsed_body.dig("brewdata", "bean", "name")
  end

  test "failed imported edit does not upload" do
    imported = create(:shot, :with_shot_data, user: @user, shot_data: ShotData.new(brewdata: {"settings" => {"temperature" => "93"}}))

    uploads = count_shot_data_uploads do
      patch shot_url(imported), params: {shot: {espresso_enjoyment: "101", brewdata: {"settings/temperature" => "94"}}}
      assert_response :unprocessable_content
    end

    assert_equal 0, uploads
    assert_equal({"settings" => {"temperature" => "93"}}, stored_brewdata(imported))
  end

  test "brewdata params on a shot without data are ignored" do
    uploads = count_shot_data_uploads do
      patch shot_url(@shot), params: {shot: {profile_title: "Manual", brewdata: {"settings/temperature" => "94"}}}
    end

    assert_response :see_other
    assert_equal 0, uploads
    assert_equal "Manual", @shot.reload.profile_title
    assert_nil @shot.parser
  end

  test "imported edit ignores nested brewdata values" do
    imported = create(:shot, :with_shot_data, user: @user, shot_data: ShotData.new(brewdata: {"settings" => {"temperature" => "93"}}))

    uploads = count_shot_data_uploads do
      patch shot_url(imported), params: {shot: {profile_title: "x", brewdata: {"settings/temperature" => {"x" => "y"}}}}
    end

    assert_response :see_other
    assert_equal 0, uploads
    assert_equal({"settings" => {"temperature" => "93"}}, stored_brewdata(imported))
  end

  test "imported edit cannot overwrite the parser through brewdata" do
    imported = create(:shot, :with_shot_data, user: @user, shot_data: ShotData.new(brewdata: {"parser" => "Parsers::DecentTcl", "settings" => {"temperature" => "93"}}))

    patch shot_url(imported), params: {shot: {profile_title: "x", brewdata: {"parser/Decent" => "Evil", "settings/temperature" => "94"}}}
    assert_response :see_other
    imported = Shot.find(imported.id)
    assert_equal "Parsers::DecentTcl", imported.parser
    assert_equal({"parser" => "Parsers::DecentTcl", "settings" => {"temperature" => "94"}}, stored_brewdata(imported))
  end

  test "imported edit ignores unknown brewdata groups" do
    imported = create(:shot, :with_shot_data, user: @user, shot_data: ShotData.new(brewdata: {"settings" => {"temperature" => "93"}}))

    patch shot_url(imported), params: {shot: {profile_title: "x", brewdata: {"missing/key" => "1", "settings/temperature" => "94"}}}
    assert_response :see_other
    assert_equal({"settings" => {"temperature" => "94"}}, stored_brewdata(imported))
  end

  test "manual create enforces daily limit by creation date" do
    @user.update!(premium_expires_at: nil)
    @shot.update!(start_time: 2.years.ago)
    create_list(:shot, Access::TIERS[:free].daily_uploads - 1, user: @user, start_time: 2.years.ago)
    assert_no_difference "Shot.count" do
      post shots_url, params: {shot: {start_time: "2020-01-01T12:00:00Z"}}
    end
    assert_response :unprocessable_content
    assert_includes response.body, "daily limit of 10 shots"
  end

  test "form coffee bags are scoped to owner and include selected archived bag" do
    @user.update!(coffee_management: "on")
    bag = create(:coffee_bag, roaster: create(:roaster, user: @user), archived_at: Time.current)
    @shot.update!(coffee_bag: bag)
    get edit_shot_url(@shot)
    assert_response :success
    assert_includes response.body, ERB::Util.html_escape(bag.full_display_name)

    foreign_bag = create(:coffee_bag, name: "Foreign coffee")
    patch shot_url(@shot), params: {shot: {coffee_bag_id: foreign_bag.id}}
    assert_response :unprocessable_content
    assert_not_includes response.body, "Foreign coffee"
    assert_equal bag, @shot.reload.coffee_bag
    patch shot_url(@shot), params: {shot: {coffee_bag_id: SecureRandom.uuid}}
    assert_response :unprocessable_content
    assert_equal bag, @shot.reload.coffee_bag
  end

  test "file uploads create imported shots and drag uploads report failures" do
    assert_difference "Shot.count" do
      post shots_url, params: {files: [fixture_file_upload(Rails.root.join("test/files/20210921T085910.shot"), "text/plain")]}
    end
    assert_redirected_to shots_url(format: :html)
    assert_not @user.shots.order(:created_at).last.manual?

    post shots_url, params: {files: [fixture_file_upload(Rails.root.join("test/files/20210921T085910.shot"), "text/plain")], drag: true}
    assert_response :ok

    post shots_url, params: {files: [fixture_file_upload(Rails.root.join("test/files/invalid_file.something"), "text/plain")], drag: true}
    assert_response :unprocessable_content
  end

  test "uploads over the size limit report the limit" do
    content = File.read("test/files/20210921T085910.shot") + (" " * Parsers::Base::MAX_FILE_SIZE)

    assert_no_difference "Shot.count" do
      post shots_url, params: {files: [Rack::Test::UploadedFile.new(StringIO.new(content), "text/plain", original_filename: "shot.shot")]}
    end

    assert_redirected_to shots_url(format: :html)
    assert_includes flash[:alert].to_json, "The limit is 10 MB"
  end

  test "uploads over the file count limit are rejected" do
    files = (ShotsController::MAX_UPLOAD_FILES + 1).times.map do
      Rack::Test::UploadedFile.new(StringIO.new("{}"), "application/json", original_filename: "shot.json")
    end

    assert_no_difference "Shot.count" do
      post shots_url, params: {files:}
    end

    assert_redirected_to shots_url(format: :html)
    assert_includes flash[:alert].to_json, "up to #{ShotsController::MAX_UPLOAD_FILES} files"
  end

  test "free users can search shots and filter by date and enjoyment" do
    @user.update!(premium_expires_at: nil, timezone: "Tokyo")
    match = create(:shot, user: @user, profile_title: "Blooming Gesha", espresso_enjoyment: 80, start_time: Time.utc(2026, 9, 29, 20))
    low = create(:shot, user: @user, profile_title: "Blooming Kenya", espresso_enjoyment: 40, start_time: Time.utc(2026, 9, 30, 9))
    other_day = create(:shot, user: @user, profile_title: "Blooming Gesha", espresso_enjoyment: 80, start_time: Time.utc(2026, 9, 30, 16))

    get shots_url
    assert_select "form[action='#{search_shots_path}'] input[name='q'][data-action='search#submit']"
    assert_select "button[data-action='panel#toggleInstantFilters']"

    post search_shots_url(format: :turbo_stream), params: {fresh_search: 1, q: "blooming gesha", start_date: "2026-09-30", min_enjoyment: 50}
    assert_response :success
    assert_select "turbo-stream[target='shots'] ##{dom_id(match)}"
    [low, other_day, @shot].each { assert_select "turbo-stream[target='shots'] ##{dom_id(it)}", count: 0 }
  end

  test "tag filters are listed with a clear link" do
    @shot.update!(tag_list: "daily")
    get shots_url(tags: "daily")
    assert_select "p", text: /Filtered by daily\./
    assert_select "a[href='#{shots_path}']", text: "Clear filters"
    assert_select "input[type='hidden'][name='tags'][value='daily']"
  end

  test "delete removes both the journal row and the shot card" do
    delete shot_url(@shot), as: :turbo_stream
    assert_response :success
    assert_select "turbo-stream[action='remove'][target='#{dom_id(@shot, :journal)}']"
    assert_select "turbo-stream[action='remove'][target='#{dom_id(@shot)}']"
    assert_not Shot.exists?(@shot.id)
  end

  test "web JSON create and destroy direct clients to API without changing shots" do
    assert_no_difference "Shot.count" do
      post shots_url, params: {shot: {profile_title: "Manual"}}, as: :json
      assert_response :not_acceptable
      delete shot_url(@shot), as: :json
      assert_response :not_acceptable
    end
  end

  test "index welcomes a user with no shots" do
    user = create(:user)
    sign_in(user)

    get shots_url

    assert_response :success
    assert_select "h2", text: /Your bar is\s+open/
    assert_select "#shot-upload-form"
    assert_select "a[href='#{new_shot_path}']", text: /Log one by hand/
    assert_select "span", text: "DAY"
    assert_includes response.body, "Decent, Beanconqueror, GaggiMate and Gaggiuino Gen 3 upload straight to Visualizer."
    assert_not_includes response.body, "No shots found"
  end

  test "index says no shots found when filters match nothing for a user with shots" do
    get shots_url(q: "zzz-no-such-shot")

    assert_response :success
    assert_select "h2", text: /Your bar is\s+open/, count: 0
    assert_includes response.body, "No shots found"
  end

  test "index says no shots found when a free user's search matches nothing despite hidden older shots" do
    user = create(:user)
    create(:shot, user:)
    create(:shot, user:, created_at: 2.months.ago)
    sign_in(user)

    get shots_url(q: "zzz-no-such-shot")

    assert_response :success
    assert_includes response.body, "No shots found"
    assert_select "h2", text: /Your older shots are\s+waiting/, count: 0
  end

  test "index tells a free user their older shots are waiting" do
    user = create(:user)
    create(:shot, user:, created_at: 2.months.ago)
    sign_in(user)

    get shots_url

    assert_response :success
    assert_select "h2", text: /Your older shots are\s+waiting/
    assert_select "strong", text: "1 shot"
    assert_includes response.body, "from over 1 month ago is safe"
    assert_select "main h2 ~ p span.whitespace-nowrap", text: "7-day"
    assert_select "h2", text: /Your bar is\s+open/, count: 0
  end

  test "index uses the plural when a free user has several older shots hidden" do
    user = create(:user)
    2.times { create(:shot, user:, created_at: 2.months.ago) }
    sign_in(user)

    get shots_url

    assert_response :success
    assert_select "strong", text: "2 shots"
    assert_includes response.body, "from over 1 month ago are safe"
    assert_select "strong", text: /uploaded over 1 month ago are hidden/, count: 0
  end

  test "index keeps the premium banner when a free user has recent shots and older ones hidden" do
    user = create(:user)
    create(:shot, user:)
    2.times { create(:shot, user:, created_at: 2.months.ago) }
    sign_in(user)

    get shots_url

    assert_response :success
    assert_select "strong", text: /uploaded over 1 month ago are hidden/
    assert_select "h2", text: /Your older shots are\s+waiting/, count: 0
  end
end
