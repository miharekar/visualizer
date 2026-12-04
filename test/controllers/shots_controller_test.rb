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

  test "manual shots can be compared without charts" do
    comparison = create(:shot, user: @user, bean_weight: "18", duration: 30)
    get "/shots/#{@shot.id}/compare/#{comparison.id}"
    assert_response :success
    assert_select "#shot-chart", count: 0
    assert_select "#compare-range", count: 0
    assert_includes response.body, "Comparison"
  end

  test "compare renders the copy URL button for signed-in and signed-out viewers" do
    comparison = create(:shot, user: @user, duration: 30)
    url = "#{shot_url(@shot)}/compare/#{comparison.id}"

    get url
    assert_select "[data-controller='clipboard'] input[value='#{url}']"

    delete session_url
    get url
    assert_response :success
    assert_select "[data-controller='clipboard'] input[value='#{url}']"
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

    imported = create(:shot, :with_information, user: @user, duration: 25)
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

  test "failed imported edit keeps submitted brewdata including blank values" do
    imported = create(:shot, :with_information, user: @user)
    imported.information.update!(brewdata: {settings: {temperature: "93", pressure: "9"}})
    patch shot_url(imported), params: {shot: {espresso_enjoyment: "101", brewdata: {"settings/temperature" => "94", "settings/pressure" => ""}}}
    assert_response :unprocessable_content
    assert_select "input[name='shot[brewdata][settings/temperature]'][value='94']"
    assert_select "input[name='shot[brewdata][settings/pressure]'][value='']"
    assert_equal "93", imported.information.reload.brewdata.dig("settings", "temperature")
    assert_equal "9", imported.information.brewdata.dig("settings", "pressure")
  end

  test "manual create enforces daily limit by creation date" do
    @user.update!(premium_expires_at: nil)
    @shot.update!(start_time: 2.years.ago)
    create_list(:shot, Shot::DAILY_LIMIT - 1, user: @user, start_time: 2.years.ago)
    assert_no_difference "Shot.count" do
      post shots_url, params: {shot: {start_time: "2020-01-01T12:00:00Z"}}
    end
    assert_response :unprocessable_content
    assert_includes response.body, "daily limit of 30 shots"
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

  def saved_beanconqueror(user: @user, **attributes)
    shot = Shot.from_file(user, Rails.root.join("test/files/beanconqueror_real.json").read)
    shot.assign_attributes(attributes)
    shot.save!
    Shot.find(shot.id)
  end

  def blank_row(shot)
    ShotInformation.where(shot_id: shot.id).update_all(data: nil, timeframe: nil, brewdata: nil, profile_fields: nil, extra: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  test "show renders the details and the chart from R2 and not from the row" do
    shot = saved_beanconqueror(public: true)
    blank_row(shot)
    Rails.cache.clear

    get shot_url(shot)

    assert_response :success
    assert_select "td", text: "Holm"
    assert_not_equal "[]", css_select("[data-shot-charts-shot-data-value]").first["data-shot-charts-shot-data-value"]
  end

  test "compare downloads both shots at the same time" do
    first = saved_beanconqueror
    second = saved_beanconqueror
    Rails.cache.clear

    peak = peak_shot_data_downloads do
      get "/shots/#{first.id}/compare/#{second.id}"
      assert_response :success
    end

    assert_operator peak, :>, 1
  end

  test "share offers the profile download from the has_profile column without a download" do
    with_profile = create(:shot, user: @user, sha: SecureRandom.hex(20), duration: 30)
    create(:shot_information, shot: with_profile, profile_fields: {"label" => "Foo"})
    without_profile = create(:shot, user: @user, sha: SecureRandom.hex(20), duration: 30)
    create(:shot_information, shot: without_profile)

    get shot_url(with_profile)
    assert_select "a[title='Download this profile'][href=?]", api_shot_profile_path(with_profile)

    get shot_url(without_profile)
    assert_select "a[title='Download this profile']", count: 0
  end

  test "the edit form shows the values from R2" do
    shot = saved_beanconqueror
    blank_row(shot)
    Rails.cache.clear

    get edit_shot_url(shot)

    assert_select "input[name='shot[brewdata][bean/name]'][value='Holm']"
  end

  test "an edit through the form writes the row and R2, bumps the version and shows on the shot page" do
    shot = saved_beanconqueror
    version = shot.information_version
    updated_at = shot.updated_at

    get edit_shot_url(shot)
    inputs = css_select("input[name^='shot[brewdata]']").to_h { [it["name"][/\[brewdata\]\[(.+)\]\z/, 1], it["value"]] }
    inputs["bean/name"] = "Edited name"
    patch shot_url(shot), params: {shot: {profile_title: shot.profile_title, brewdata: inputs}}
    assert_response :see_other

    after = Shot.find(shot.id)
    assert_not_equal version, after.information_version
    assert_equal "Edited name", ShotInformation.find_by!(shot_id: shot.id).brewdata.dig("bean", "name")
    assert_equal "Edited name", JSON.parse(Zlib.gunzip(ShotInformation.download_remote_body(shot.id))).dig("brewdata", "bean", "name")
    assert_equal 0, count_shot_data_downloads { assert_equal "Edited name", after.shot_data.brewdata.dig("bean", "name") }
    get shot_url(shot)
    assert_select "td", text: "Edited name"
    assert_operator after.updated_at, :>=, updated_at
  end
end
