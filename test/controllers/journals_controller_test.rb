require "test_helper"

class JournalsControllerTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier
  include Paginatable

  setup do
    host! "visualizer.test"
    https!
    @user = create(:user, :premium, timezone: "Ljubljana", journal_enabled: true)
    @shot = create(:shot, :with_information, user: @user, duration: 28, bean_weight: "18", espresso_notes: "<p><strong>Sweet</strong></p>")
    sign_in(@user)
  end

  test "index shows the Extracted 2026 banner to a user with a 2026 shot" do
    create(:shot, user: @user, start_time: Time.utc(2026, 3, 1))

    get shots_url

    assert_select "#journal-results"
    assert_select "[data-controller~='journal-columns'] a[href='/yearly_brew/2026']", text: /Get your cards/
    assert_select "[data-controller~='journal-columns'] a[href='/yearly_brew/2026']", text: /Extracted\s+2026/
  end

  test "index has no Extracted banner without 2026 shots" do
    user = create(:user, :premium, journal_enabled: true)
    create(:shot, user:, start_time: Time.utc(2025, 12, 31, 23, 59))
    sign_in(user)

    get shots_url

    assert_select "#journal-results"
    assert_select "a[href='/yearly_brew/2026']", count: 0
  end

  test "initial index renders framed results and only visible cells without morphing" do
    get shots_url
    assert_response :success
    assert_equal "text/html", response.media_type
    assert_select "turbo-frame#journal-editor", count: 1
    assert_select "turbo-frame#journal-results", count: 1
    assert_select "#journal-results > div.relative.overflow-auto", count: 1
    assert_select "[data-controller='journal-selection'] div.relative > [data-journal-selection-target='toolbar'].absolute", count: 1
    assert_select "turbo-frame#journal-results [data-journal-selection-target='toolbar']", count: 0
    assert_select "[data-controller='pull-refresh'][data-pull-refresh-browser-value='true'] [data-pull-refresh-target='indicator']", count: 1
    assert_select "body.overscroll-y-none", count: 1
    assert_select "footer > div.hidden", count: 1
    assert_select "#journal-columns-panel input[type='checkbox']", count: 0
    assert_select "#journal-columns-panel button[data-action='journal-columns#cancel']", text: "Cancel"
    assert_select "#journal-columns-panel button[data-action='journal-columns#reset']", text: "Reset to defaults"
    assert_select "#journal-columns-panel [data-action*='keydown']", count: 0
    assert_select "#journal-columns-panel [data-journal-columns-target='list'][data-hidden='false']", count: 1
    assert_select "#journal-columns-panel [data-journal-columns-target='list'][data-hidden='true']", count: 1
    assert_select "form[action='#{shots_path}'][method='get'][data-turbo-frame='journal-results']" do
      assert_select "input[type='search'][name='q'][placeholder='Search coffee, notes, tags...']"
      assert_select "label", count: 0
    end
    assert_select "form[action='#{edit_journal_path}'][method='get'][data-turbo-frame='journal-editor']"
    assert_select "turbo-frame#journal-results tr##{dom_id(@shot, :journal)}" do
      assert_equal Journal.new(@user).visible_columns, css_select("td[data-column]").pluck("data-column")
      Journal.new(@user).visible_columns.each do |field|
        assert_select "td##{Journal.cell_id(@shot, field)}[data-column='#{field}']", count: 1
      end
      assert_select "td[data-column] turbo-frame, [data-controller], form:not([action='#{shot_path(@shot)}'])", count: 0
      assert_select "form", count: 1
      assert_select "td[data-column='actions'] form[action='#{shot_path(@shot)}'] input[name='_method'][value='delete']", count: 1
    end
    assert_select "tr##{dom_id(@shot, :journal)}[data-id='#{@shot.id}']", count: 1
    assert_select "turbo-frame#journal-results table[data-controller='journal-table'][data-journal-table-url-value='#{journal_path}'][data-action='input->journal-table#dirty change->journal-table#save keydown->journal-table#navigate']", count: 1
    assert_select "td[data-column='espresso_notes'], td[data-column='private_notes'], td[data-column='tag_list']", count: 0
    assert_select "[method='morph'], [refresh='morph'], meta[name='turbo-refresh-method'][content='morph']", count: 0
  end

  test "rows render without any visible column" do
    @user.update!(journal_columns: [])
    get shots_url
    assert_response :success
    assert_select "tr##{dom_id(@shot, :journal)} td", count: 1
    assert_select "tr##{dom_id(@shot, :journal)} td[data-column]", count: 0
  end

  test "GET searches return HTML results and pagination targets their search scoped IDs" do
    matching = create_list(:shot, Journal::PAGE_SIZE + 1, user: @user, bean_type: "Gesha")
    get shots_url, params: {q: "Gesha"}, headers: {"Turbo-Frame" => "journal-results"}
    assert_response :success
    assert_equal "text/html", response.media_type
    assert_select "turbo-frame#journal-results", count: 1
    assert_select "turbo-stream[action='append']", count: 0
    assert_select "tr##{dom_id(@shot, :journal)}", count: 0
    first_ids = css_select("tbody tr").pluck("id")
    assert_equal Journal::PAGE_SIZE, first_ids.size
    rows_id = css_select("tbody").first["id"]
    cursor = css_select("turbo-frame[id^='journal-cursor-']").first
    cursor_id = cursor["id"]
    next_url = cursor["src"]
    query = Rack::Utils.parse_query(URI.parse(next_url).query)
    assert_equal "Gesha", query.fetch("q")
    assert_equal "journal-rows-#{query.fetch('journal_search_id')}", rows_id
    assert_equal "journal-cursor-#{query.fetch('journal_search_id')}", cursor_id

    get shots_url, params: {q: "No matching coffee"}, headers: {"Turbo-Frame" => "journal-results"}
    assert_response :success
    new_rows_id = css_select("tbody").first["id"]
    assert_not_equal rows_id, new_rows_id
    assert_select "turbo-frame#journal-results tbody tr", count: 0

    get next_url, headers: {"Turbo-Frame" => cursor_id}
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream", count: 2
    assert_select "turbo-stream[action='append'][target='#{rows_id}']", count: 1
    assert_select "turbo-stream[action='replace'][target='#{cursor_id}']", count: 1
    assert_select "turbo-stream[target='#{new_rows_id}'], turbo-stream[target='journal-rows']", count: 0
    assert_select "turbo-frame##{cursor_id}[src]", count: 0
    second_ids = css_select("tr").pluck("id")
    assert_empty first_ids & second_ids
    assert_equal matching.map { dom_id(it, :journal) }.sort, (first_ids + second_ids).sort
    get shots_url(format: :html), params: query
    assert_response :success
    assert_select "turbo-frame#journal-results tbody tr", count: 1
  end

  test "editor loads owned shots and rejects missing selections" do
    get edit_journal_url, params: {ids: [@shot.id], field: "espresso_notes"}
    assert_response :success
    assert_select "turbo-frame#journal-editor"
    assert_select "turbo-frame#journal-editor dialog[data-controller='journal-dialog'][closedby='closerequest']:not([title])" do
      assert_select "form .flex.justify-end > button[data-action='journal-dialog#close'] + input[type='submit']"
      assert_select "form[action='#{journal_path}']"
    end
    assert_includes response.body, "Sweet"

    get edit_journal_url, params: {field: "espresso_notes"}
    assert_response :unprocessable_content
    assert_select "turbo-frame#journal-editor dialog p", text: /Choose up to/
    get edit_journal_url, params: {ids: [create(:shot).id], field: "espresso_notes"}
    assert_response :not_found
  end

  test "cell updates only submitted field and dependent ratio" do
    update_field("bean_weight", "20")
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action='replace'][target='#{Journal.cell_id(@shot, 'bean_weight')}'] td##{Journal.cell_id(@shot, 'bean_weight')}"
    assert_select "turbo-stream[action='replace'][target='#{Journal.cell_id(@shot, 'ratio')}']"
    assert_select "turbo-stream[target='#{Journal.cell_id(@shot, 'drink_weight')}']", count: 0
    assert_select "turbo-stream[action='update']", count: 0
    assert_equal "20", @shot.reload.bean_weight
    assert_equal "<p><strong>Sweet</strong></p>", @shot.rich_text_html(:espresso_notes)
  end

  test "coffee and grinder dropdowns can overflow their dialog" do
    @user.update!(coffee_management: "on")
    %w[coffee grinder_model].each do |field|
      get edit_journal_url, params: {ids: [@shot.id], field:}
      assert_response :success
      assert_select "dialog.overflow-visible [data-combobox-target='list']"
    end
  end

  test "same field is last write wins and neighboring edits survive" do
    @shot.update!(bean_weight: "19", drink_weight: "42")
    update_field("bean_weight", "20")
    assert_response :success
    update_field("bean_weight", "21")
    assert_response :success
    assert_equal "21", @shot.reload.bean_weight
    assert_equal "42", @shot.drink_weight
  end

  test "invalid cell keeps attempted value and returns a direct 422 stream" do
    update_field("espresso_enjoyment", "101")
    assert_response :unprocessable_content
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    cell_id = Journal.cell_id(@shot, "espresso_enjoyment")
    assert_select "turbo-stream[action='replace'][target='#{cell_id}']", count: 1
    assert_select "turbo-stream td##{cell_id}[data-unsaved][data-failed] input##{cell_id}_value[value='101']", count: 1
    assert_select "turbo-stream td##{cell_id} > p", text: /Espresso enjoyment must be less than or equal to 100/
    assert_includes response.body, "101"
    assert_includes response.body, "Espresso enjoyment must be less than or equal to 100"
  end

  test "editor bulk save clears editor and preserves unrelated fields" do
    other = create(:shot, user: @user)
    update_field("tag_list", "daily", ids: [@shot.id, other.id], editor: true)
    assert_response :success
    assert_select "turbo-stream[action='update'][target='journal-editor']"
    assert_equal "daily", @shot.reload.tag_list
    assert_equal "daily", other.reload.tag_list
    assert_equal "18", @shot.bean_weight
  end

  test "invalid editor save renders its attempted value in a replacement dialog" do
    update_field("espresso_enjoyment", "101", editor: true)
    assert_response :unprocessable_content
    assert_select "turbo-stream[action='replace'][target='journal-editor'] dialog" do
      assert_select "input[name='value'][value='101']"
      assert_select "p", text: /Espresso enjoyment must be less than or equal to 100/
    end
  end

  test "bulk tags editor starts with the shared intersection" do
    @shot.update!(tag_list: "sweet,daily,first")
    other = create(:shot, user: @user, tag_list: "daily,sweet,second")
    get edit_journal_url, params: {ids: [@shot.id, other.id], field: "tag_list"}, headers: {"Turbo-Frame" => "journal-editor"}
    assert_response :success
    assert_select "turbo-frame#journal-editor input[name='value'][value='daily,sweet']"
    assert_select "input[name='ids[]']", count: 2

    other.update!(tag_list: "second")
    get edit_journal_url, params: {ids: [@shot.id, other.id], field: "tag_list"}
    assert_response :success
    assert_equal "", css_select("input[name='value']").first["value"].to_s
    assert_equal "daily,first,sweet", @shot.reload.tag_list
    assert_equal "second", other.reload.tag_list
  end

  test "bulk transaction rolls back eager tag assignments and earlier shots" do
    other = create(:shot, user: @user)
    first, last = [@shot, other].sort_by(&:id)
    last.update_columns(acidity: 99) # rubocop:disable Rails/SkipsModelValidations
    assert_raises ActiveRecord::RecordInvalid do
      Journal.new(@user).update([first, last], field: "tag_list", value: "test")
    end
    assert_equal "18", @shot.reload.bean_weight
    assert_empty first.reload.tags
    assert_empty last.reload.tags
    assert_empty @user.reload.tags
  end

  test "journal dates are readonly for manual and imported shots" do
    manual = create(:shot, user: @user)
    original = manual.reload.start_time
    update_field("start_time", "2026-01-01T08:30:00", ids: [manual.id, @shot.id], editor: true)
    assert_response :unprocessable_content
    assert_equal original, manual.reload.start_time
    get edit_journal_url, params: {ids: [manual.id], field: "start_time"}
    assert_response :unprocessable_content
    assert_raises(Journal::InvalidChange) { Journal.new(@user).update([manual.id], field: "start_time", value: "2026-01-01T08:30:00") }
  end

  test "foreign shots return plain 404s and foreign coffee bags are rejected" do
    update_field("bean_weight", "20", ids: [@shot.id, create(:shot).id])
    assert_response :not_found
    assert_equal "text/plain", response.media_type
    assert_equal "18", @shot.reload.bean_weight

    @user.update!(coffee_management: "on")
    patch journal_url, params: {ids: [@shot.id], field: "coffee", value: create(:coffee_bag).id, editor: true}, headers: stream_headers
    assert_response :unprocessable_content
    assert_select "turbo-stream[action='replace'][target='journal-editor'] p", text: "Choose a coffee bag"
    assert_nil @shot.reload.coffee_bag_id
  end

  test "coffee saves refresh only the coffee cell" do
    @user.update!(coffee_management: "on")
    bag = create(:coffee_bag, roaster: create(:roaster, user: @user))
    patch journal_url, params: {ids: [@shot.id], field: "coffee", value: bag.id, editor: true}, headers: stream_headers
    assert_response :success
    assert_equal bag.id, @shot.reload.coffee_bag_id
    assert_equal bag.name, @shot.bean_type
    assert_select "turbo-stream[action='replace'][target='#{Journal.cell_id(@shot, 'coffee')}']"
    assert_select "turbo-stream[target='#{Journal.cell_id(@shot, 'roast_date')}'], turbo-stream[target='#{Journal.cell_id(@shot, 'bean_weight')}']", count: 0
    assert_equal "#{bag.name} - #{bag.roaster.name} (#{bag.roast_date.to_fs(:long)})", Journal.new(@user).value(@shot, "coffee")
    update_field("bean_brand", "Override")
    assert_response :unprocessable_content
  end

  test "coffee editor lists active bags plus current ones" do
    @user.update!(coffee_management: "on")
    roaster = create(:roaster, user: @user)
    current = create(:coffee_bag, roaster:, name: "Current", archived_at: Time.current)
    active = create(:coffee_bag, roaster:, name: "Active")
    archived = create(:coffee_bag, roaster:, name: "Archived", archived_at: Time.current)
    @shot.update!(coffee_bag: current)
    get edit_journal_url, params: {ids: [@shot.id], field: "coffee"}
    assert_response :success
    assert_select "input[name='value'][value='#{current.id}']"
    assert_select "li[data-id='#{current.id}']"
    assert_select "li[data-id='#{active.id}']"
    assert_select "li[data-id='#{archived.id}']", count: 0
  end

  test "coffee modal only accepts bag ID and blank bulk selection cannot detach bags" do
    @user.update!(coffee_management: "on")
    bag = create(:coffee_bag, roaster: create(:roaster, user: @user))
    @shot.update!(coffee_bag: bag)
    other = create(:shot, user: @user, coffee_bag: bag)
    get edit_journal_url, params: {ids: [@shot.id], field: "coffee"}
    assert_response :success
    assert_select "input[name='value'][value='#{bag.id}']"
    assert_select "input[name='attributes[bean_brand]'], input[name='attributes[canonical_coffee_bag_id]']", count: 0

    [nil, ""].each do |id|
      patch journal_url, params: {ids: [@shot.id, other.id], field: "coffee", value: id, editor: true}, headers: stream_headers
      assert_response :unprocessable_content
      assert_select "turbo-stream[target='journal-editor'] input[name='ids[]']", count: 2
      assert_equal bag.id, @shot.reload.coffee_bag_id
      assert_equal bag.id, other.reload.coffee_bag_id
    end

    patch journal_url, params: {ids: [@shot.id], field: "coffee", value: bag.id, attributes: {bean_brand: "Override", roast_date: "Wrong", canonical_coffee_bag_id: SecureRandom.uuid}}, headers: stream_headers
    assert_response :success
    assert_equal bag.roaster.name, @shot.reload.bean_brand
    assert_not_equal "Wrong", @shot.roast_date
    assert_nil @shot.canonical_coffee_bag_id
  end

  test "unmanaged coffee field edits clear canonical association without overwriting neighboring fields" do
    roaster = CanonicalRoaster.create!(name: "Original roaster")
    bag = CanonicalCoffeeBag.create!(name: "Original coffee", canonical_roaster: roaster)
    assert_not @user.coffee_management_enabled?
    %w[bean_brand bean_type].each do |field|
      @shot.update!(canonical_coffee_bag: bag)
      neighbor = field == "bean_brand" ? "bean_type" : "bean_brand"
      original_neighbor = @shot.public_send(neighbor)
      update_field(field, "Custom #{field}", editor: true)
      assert_response :success
      assert_nil @shot.reload.canonical_coffee_bag_id
      assert_equal "Custom #{field}", @shot.public_send(field)
      assert_equal original_neighbor, @shot.public_send(neighbor)
      assert_equal "18", @shot.bean_weight
    end
  end

  test "journal needs premium" do
    @user.update!(premium_expires_at: nil)
    get shots_url
    assert_select "turbo-frame#journal-results", count: 0
    assert_select "#shots"
    assert_select "input[type='checkbox'][name='journal']", count: 0
    update_field("bean_weight", "20")
    assert_response :not_found
    get edit_journal_url, params: {ids: [@shot.id], field: "espresso_notes"}
    assert_response :not_found
    post journal_url
    assert_redirected_to premium_index_url(anchor: "journal")
    assert_equal "18", @shot.reload.bean_weight
  end

  test "free users see the toggle until they click through to premium" do
    @user.update!(journal_enabled: false, premium_expires_at: nil)
    get shots_url
    assert_select "form[action='#{journal_path}'][data-turbo='false'] input[type='checkbox'][name='journal']:not([checked])"

    post journal_url
    assert_redirected_to premium_index_url(anchor: "journal")
    get shots_url
    assert_select "#shots"
    assert_select "input[type='checkbox'][name='journal']", count: 0

    @user.update!(premium_expires_at: 1.month.from_now)
    get shots_url
    assert_select "turbo-frame#journal-results"
    assert_select "input[type='checkbox'][name='journal'][checked]"
  end

  test "toggle switches between journal and standard view" do
    get shots_url
    assert_select "turbo-frame#journal-results"
    assert_select "form[action='#{journal_path}'] input[name='_method'][value='delete']"
    assert_select "input[type='checkbox'][name='journal'][checked]"

    delete journal_url
    assert_redirected_to shots_url(format: :html)
    get shots_url
    assert_select "turbo-frame#journal-results", count: 0
    assert_select "#shots"
    assert_select "form[action='#{journal_path}'] input[name='_method']", count: 0
    assert_select "input[type='checkbox'][name='journal']:not([checked])"

    post journal_url
    assert_redirected_to shots_url(format: :html)
    get shots_url
    assert_select "turbo-frame#journal-results"
  end

  test "search debounces without a submit button" do
    get shots_url
    assert_select "form[data-turbo-frame='journal-results'][data-action*='input->search#submit']"
    assert_select "form[data-turbo-frame='journal-results'] input[type='submit']", count: 0
  end

  test "coffee and tag filters are listed with a clear link and unknown bags are ignored" do
    @user.update!(coffee_management: "on")
    bag = create(:coffee_bag, roaster: create(:roaster, user: @user))
    @shot.update!(coffee_bag: bag, tag_list: "daily")
    get shots_url, params: {coffee_bag: bag.id, tags: "daily", q: "Kenya"}
    assert_response :success
    assert_select "p", text: /Filtered by #{Regexp.escape(bag.display_name)} and daily\./
    assert_select "a[href='#{shots_path(q: 'Kenya')}']", text: "Clear filters"
    assert_select "tr##{dom_id(@shot, :journal)}"

    get shots_url, params: {coffee_bag: SecureRandom.uuid}
    assert_response :success
    assert_select "a", text: "Clear filters", count: 0
    assert_select "tr##{dom_id(@shot, :journal)}"
  end

  test "clearing and metadata merge preserve untouched values" do
    @user.update!(shot_metadata_fields: %w[basket water])
    @shot.update!(metadata: {basket: "VST", water: "soft"})
    update_field("metadata:basket", "IMS")
    assert_response :success
    update_field("bean_weight", "")
    assert_response :success
    assert_equal "", @shot.reload.bean_weight
    assert_equal({"basket" => "IMS", "water" => "soft"}, @shot.metadata)
    update_field("metadata:unknown", "bad")
    assert_response :unprocessable_content
    assert_equal({"basket" => "IMS", "water" => "soft"}, @shot.reload.metadata)
  end

  test "metadata merge uses current request rather than editor snapshot" do
    @user.update!(shot_metadata_fields: %w[basket water])
    @shot.update!(metadata: {basket: "VST", water: "soft"})
    journal = Journal.new(@user)
    snapshot = journal.shots([@shot.id], fields: journal.visible_columns).first
    @shot.update!(metadata: {basket: "VST", water: "hard"})
    update_field("metadata:basket", "IMS")
    assert_response :success
    assert_equal({"basket" => "IMS", "water" => "hard"}, @shot.reload.metadata)
    assert_equal "soft", snapshot.metadata["water"]
  end

  test "rich notes retain formatting and can be cleared" do
    update_field("espresso_notes", "<p><em>Peach</em></p>", editor: true)
    assert_response :success
    assert_equal "<p><em>Peach</em></p>", @shot.reload.rich_text_html(:espresso_notes)
    update_field("espresso_notes", "", editor: true)
    assert_response :success
    assert_nil @shot.reload.rich_text_html(:espresso_notes)
  end

  test "manual duration edits validate input while dates remain readonly" do
    manual = create(:shot, user: @user)
    original = manual.reload.start_time
    update_field("start_time", "2026-01-01T08:30:00", ids: [manual.id])
    assert_response :unprocessable_content
    assert_equal original, manual.reload.start_time
    update_field("duration", "30.5", ids: [manual.id])
    assert_response :success
    assert_equal 30.5, manual.reload.duration
    %w[-1 no NaN Infinity 1e999].each do |value|
      update_field("duration", value, ids: [manual.id])
      assert_response :unprocessable_content
    end
    update_field("start_time", "bad", ids: [manual.id])
    assert_response :unprocessable_content
    update_field("duration", "30")
    assert_response :unprocessable_content
  end

  test "score validation is shared without rejecting unrelated legacy values" do
    @shot.update!(espresso_enjoyment: 101)
    update_field("profile_title", "Unrelated change")
    assert_response :success
    %w[-1 101 2.5 NaN nope].each do |value|
      update_field("espresso_enjoyment", value)
      assert_response :unprocessable_content
      assert_equal 101, @shot.reload.espresso_enjoyment
    end
    update_field("espresso_enjoyment", "")
    assert_response :success
    assert_nil @shot.reload.espresso_enjoyment
    update_field("profile_title", %w[not scalar])
    assert_response :unprocessable_content
    assert_equal "Unrelated change", @shot.reload.profile_title
  end

  test "cells and bulk editors expose matching numeric constraints" do
    manual = create(:shot, user: @user)
    @user.update!(journal_columns: %w[duration acidity espresso_enjoyment])
    get shots_url
    assert_select "tr##{dom_id(manual, :journal)}" do
      assert_select "td[data-column='duration'] input[type='number'][min='0'][step='any']"
      assert_select "td[data-column='acidity'] input[type='number'][min='0'][max='15'][step='1']"
    end
    {duration: nil, acidity: 15, espresso_enjoyment: 100}.each do |field, max|
      get edit_journal_url, params: {ids: [manual.id], field:}
      assert_select "input#journal-editor-value[type='number'][min='0']" do |inputs|
        assert_equal max.to_s, inputs.first["max"].to_s
      end
    end
  end

  test "editor keeps each field's label and input in one block above the buttons" do
    get edit_journal_url, params: {ids: [@shot.id], field: "bean_weight"}
    assert_select "dialog fieldset > div > label + input#journal-editor-value", count: 1
    get edit_journal_url, params: {ids: [@shot.id], field: "grinder_model"}
    assert_select "dialog fieldset > div > label + div[data-controller='combobox'] input#journal-editor-value", count: 1
  end

  test "zero enjoyment renders as unrated" do
    @shot.update!(espresso_enjoyment: 0)
    get shots_url
    assert_select "td[data-column='espresso_enjoyment'] input[name='value']:not([value]):not([style])", count: 1
    get edit_journal_url, params: {ids: [@shot.id], field: "espresso_enjoyment"}
    assert_select "input#journal-editor-value:not([value])", count: 1
    @shot.update!(espresso_enjoyment: 85)
    assert_equal 85, Journal.new(@user).value(@shot, "espresso_enjoyment")
  end

  test "cells carry no form or token and rely on the CSRF header" do
    ActionController::Base.allow_forgery_protection = true
    get shots_url
    cell_id = Journal.cell_id(@shot, "bean_weight")
    assert_select "td##{cell_id}[data-column='bean_weight']" do
      assert_select "form", count: 0
      assert_select "input", count: 1
      assert_select "input##{cell_id}_value[name='value'][value='18'][enterkeyhint='go']"
    end
    assert_select "td input[name='authenticity_token']", count: 0
    token = css_select("meta[name='csrf-token']").first["content"]

    patch journal_url(ids: [@shot.id], field: "bean_weight"), params: {value: "19"}, headers: stream_headers
    assert_response :unprocessable_content
    assert_equal "18", @shot.reload.bean_weight
    patch journal_url(ids: [@shot.id], field: "bean_weight"), params: {value: "19"}, headers: stream_headers.merge("X-CSRF-Token" => token)
    assert_response :success
    assert_equal "19", @shot.reload.bean_weight
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "manual editing validates invalid input even when its cast value is unchanged" do
    manual = create(:shot, user: @user, duration: 0, espresso_enjoyment: 2)
    {"espresso_enjoyment" => ["2.5", 2], "duration" => ["nope", 0]}.each do |field, (input, stored)|
      update_field(field, input, ids: [manual.id])
      assert_response :unprocessable_content
      assert_equal stored, manual.reload[field]

      patch shot_url(manual), params: {shot: {field => input}}
      assert_response :unprocessable_content
      assert_equal stored, manual.reload[field]
    end
  end

  test "column preferences accept forms and reset with redirects" do
    headers = {"Accept" => "text/vnd.turbo-stream.html, text/html"}
    patch(profile_journal_columns_url, params: {columns: %w[bean_type start_time]}, headers:)
    assert_response :see_other
    assert_redirected_to shots_path(format: :html)
    assert_equal %w[bean_type start_time], @user.reload.journal_columns
    follow_redirect!(headers:)
    assert_equal "text/html", response.media_type
    assert_select "turbo-frame#journal-results table", count: 1
    assert_select "td[data-column='duration'], turbo-stream[action='append']", count: 0
    patch(profile_journal_columns_url, params: {columns: ["user_id"]}, headers:)
    assert_redirected_to shots_path(format: :html)
    assert_equal [], @user.reload.journal_columns
    patch(profile_journal_columns_url, params: {columns: Journal.new(@user).default_columns}, headers:)
    assert_response :see_other
    assert_redirected_to shots_path(format: :html)
    assert_nil @user.reload[:journal_columns]
    journal = Journal.new(@user)
    assert_equal journal.default_columns, journal.visible_columns
    follow_redirect!(headers:)
    assert_equal "text/html", response.media_type
    assert_select "turbo-frame#journal-results td[data-column='duration']", count: 1
    assert_select "turbo-stream[action='append']", count: 0
  end

  test "empty visible columns stay empty and new metadata stays hidden" do
    patch profile_journal_columns_url, params: {columns: %w[profile_title start_time profile_title]}
    assert_equal %w[profile_title start_time], @user.reload.journal_columns
    @user.update!(shot_metadata_fields: ["basket"])
    assert_equal %w[profile_title start_time], Journal.new(@user).visible_columns

    patch profile_journal_columns_url
    assert_equal [], @user.reload.journal_columns
    assert_equal [], Journal.new(@user).visible_columns
  end

  test "default and saved columns follow coffee management mode" do
    assert_equal %w[espresso_enjoyment start_time bean_brand bean_type profile_title bean_weight grinder_setting grinder_model drink_weight duration actions], Journal.new(@user).default_columns
    @user.update!(journal_columns: %w[coffee profile_title])
    assert_equal %w[bean_brand bean_type profile_title], Journal.new(@user).visible_columns

    @user.update!(coffee_management: "on", journal_columns: %w[bean_brand profile_title roast_date bean_type])
    journal = Journal.new(@user)
    assert_equal %w[espresso_enjoyment start_time coffee profile_title bean_weight grinder_setting grinder_model drink_weight duration actions], journal.default_columns
    assert_equal %w[coffee profile_title], journal.visible_columns
    assert_empty journal.columns.keys & Journal::BAG_FIELDS
  end

  test "tasting assessment columns come after metadata fields" do
    @user.update!(shot_metadata_fields: %w[basket])
    columns = Journal.new(@user).columns.keys
    assert_equal Shot::TASTING_ASSESSMENT_ATTRIBUTES.map(&:to_s), columns.last(Shot::TASTING_ASSESSMENT_ATTRIBUTES.size)
    assert_includes columns, "metadata:basket"
  end

  test "saving columns replaces preferences for unavailable fields" do
    @user.update!(journal_columns: %w[metadata:basket profile_title])
    get shots_url
    assert_response :success
    assert_select "td[data-column='metadata:basket']", count: 0

    patch profile_journal_columns_url, params: {columns: %w[profile_title start_time]}
    assert_response :see_other
    assert_equal %w[profile_title start_time], @user.reload.journal_columns
  end

  test "column redirects preserve only permitted submitted filters on save reset and error" do
    query = {q: "Gesha", coffee_bag: SecureRandom.uuid, tags: "daily"}
    [{columns: ["duration"]}, {columns: Journal.new(@user).default_columns}, {columns: "invalid"}].each do |settings|
      patch profile_journal_columns_url, params: settings.merge(query: query.merge(format: "json", before: "old", user_id: SecureRandom.uuid))
      assert_response :see_other
      assert_redirected_to shots_path(**query, format: :html)
    end
  end

  test "readonly dispatch never invokes shot methods" do
    journal = Journal.new(@user)
    %w[destroy! touch reload save!].each do |field|
      assert_nil journal.value(@shot, field)
      update_field(field, "bad")
      assert_response :unprocessable_content
      get edit_journal_url, params: {ids: [@shot.id], field:}
      assert_response :unprocessable_content
    end
    assert Shot.exists?(@shot.id)
    @shot.update!(tag_list: "daily")
    assert_equal "daily", journal.value(@shot, "tag_list")
    assert_equal "18", journal.value(@shot, "bean_weight")
  end

  test "guests cannot read or write journal" do
    delete session_url
    get edit_journal_url, params: {ids: [@shot.id], field: "espresso_notes"}
    assert_redirected_to new_session_url
    update_field("bean_weight", "20")
    assert_redirected_to new_session_url
    assert_equal "18", @shot.reload.bean_weight
  end

  test "journal stays hidden until it is enabled" do
    @user.update!(journal_enabled: false)
    get edit_journal_url, params: {ids: [@shot.id], field: "espresso_notes"}
    assert_response :not_found
    update_field("bean_weight", "20")
    assert_response :not_found
    assert_equal "text/plain", response.media_type
    patch profile_journal_columns_url, params: {columns: %w[profile_title]}
    assert_response :not_found
    delete journal_url
    assert_response :not_found
    assert_equal "18", @shot.reload.bean_weight
    assert_nil @user.reload[:journal_columns]

    get shots_url
    assert_response :success
    assert_select "turbo-frame#journal-results", count: 0
    assert_select "#shots"
    assert_select "[data-controller='pull-refresh'][data-pull-refresh-browser-value='false']", count: 1
    assert_select "body.overscroll-y-none, footer > div.hidden", count: 0
    assert_select "form[action='#{journal_path}'][data-turbo='true'] input[type='checkbox'][name='journal']:not([checked])"

    post journal_url
    assert_redirected_to shots_url(format: :html)
    assert @user.reload.journal_enabled?
  end

  test "only premium users can enable the journal" do
    @user.update!(journal_enabled: false, premium_expires_at: nil)
    get edit_profile_url
    assert_select "input[name='user[journal_enabled]']", count: 0
    patch profile_url, params: {user: {name: "Barista", journal_enabled: "1"}}
    assert_equal "Barista", @user.reload.name
    assert_not @user[:journal_enabled]

    @user.update!(premium_expires_at: 1.month.from_now)
    get edit_profile_url
    assert_select "input[type='checkbox'][name='user[journal_enabled]']"
    patch profile_url, params: {user: {journal_enabled: "1"}}
    assert @user.reload.journal_enabled?
  end

  test "malformed duplicate and oversized selections are rejected" do
    [[], "bad", [@shot.id] * 2, ["bad"], Array.new(Journal::MAX_BATCH + 1) { SecureRandom.uuid }].each do |ids|
      update_field("bean_weight", "20", ids:)
      assert_response :unprocessable_content
    end
  end

  test "list loads full shot columns without telemetry or unused associations" do
    journal = Journal.new(@user)
    shots = journal.for_list(@user.shots).to_a
    shot = shots.first
    assert shot.has_attribute?(:barista)
    assert shot.has_attribute?(:espresso_notes)
    assert shot.has_attribute?(:metadata)
    assert_not shot.association(:rich_text_espresso_notes).loaded?
    assert_not shot.association(:tags).loaded?
    assert_not shot.association(:image_attachment).loaded?
    assert_not shot.association(:information).loaded?
    assert_not shot.manual?
  end

  test "list previews use plain notes without loading rich text" do
    @user.update!(shot_metadata_fields: %w[basket water])
    journal = Journal.new(@user)
    @user.update!(journal_columns: journal.columns.keys)
    shots = journal.for_list(@user.shots).to_a
    helper = Object.new.extend(JournalHelper)
    helper.define_singleton_method(:journal) { journal }
    queries = []
    capture = ->(*args) { queries << args.last[:sql] unless args.last[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(capture, "sql.active_record") do
      shots.each do |shot|
        journal.columns.each_key { helper.journal_display(shot, it) }
        shot.manual?
        assert_not shot.association(:rich_text_espresso_notes).loaded?
        assert_equal "Sweet", helper.journal_display(shot, "espresso_notes")
      end
    end
    assert_empty queries
  end

  test "cursor pagination handles tied timestamps" do
    timestamp = Time.current.change(usec: 0)
    @shot.update!(start_time: timestamp)
    create_list(:shot, Journal::PAGE_SIZE + 1, user: @user, start_time: timestamp)
    journal = Journal.new(@user)
    first, cursor = paginate_with_cursor(journal.for_list(@user.shots), items: Journal::PAGE_SIZE, by: :start_time, cursor: {})
    assert_equal Journal::PAGE_SIZE, first.size
    assert_equal timestamp, Paginatable.decrypt_time(cursor.fetch(:before))
    assert_equal first.last.id, cursor.fetch(:before_id)
    encrypted_time = cursor.fetch(:before)
    second, cursor = paginate_with_cursor(journal.for_list(@user.shots), items: Journal::PAGE_SIZE, by: :start_time, cursor:)
    assert_nil cursor
    assert_empty(first.map(&:id) & second.map(&:id))
    assert_equal @user.shots.count, (first + second).size
    assert_raises(ActionController::BadRequest) { paginate_with_cursor(journal.for_list(@user.shots), by: :start_time, cursor: {before: "bad", before_id: @shot.id}) }
    assert_raises(ActionController::BadRequest) { paginate_with_cursor(journal.for_list(@user.shots), by: :start_time, cursor: {before: encrypted_time, before_id: "bad"}) }
    assert_raises(ActionController::BadRequest) { paginate_with_cursor(journal.for_list(@user.shots), by: :start_time, cursor: {before: encrypted_time}) }
    assert_raises(ActionController::BadRequest) { paginate_with_cursor(journal.for_list(@user.shots), by: :start_time, cursor: {before: timestamp.iso8601, before_id: @shot.id}) }
  end

  test "cursor survives deletion of its last row" do
    create_list(:shot, Journal::PAGE_SIZE + 1, user: @user)
    journal = Journal.new(@user)
    first, cursor = paginate_with_cursor(journal.for_list(@user.shots), items: Journal::PAGE_SIZE, by: :start_time, cursor: {})
    Shot.find(cursor.fetch(:before_id)).destroy!
    second, = paginate_with_cursor(journal.for_list(@user.shots), items: Journal::PAGE_SIZE, by: :start_time, cursor:)
    assert_not_empty second
    assert_empty(first.map(&:id) & second.map(&:id))
  end

  test "search combines coffee and tags without matching brew timestamps" do
    shot = create(:shot, user: @user, bean_type: "Gesha", start_time: Time.utc(2026, 9, 17, 22, 15), tag_list: "daily")
    journal = Journal.new(@user)
    assert_equal [shot.id], journal.search(q: "Gesha daily").pluck(:id)
    assert_empty journal.search(q: "Gesha daily 2026-09-17")
  end

  private

  def stream_headers
    {"Accept" => "text/vnd.turbo-stream.html"}
  end

  def update_field(field, value, ids: [@shot.id], editor: false)
    patch journal_url, params: {ids:, field:, value:, editor:}, headers: stream_headers
  end
end
