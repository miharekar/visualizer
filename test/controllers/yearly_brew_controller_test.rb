require "test_helper"

class YearlyBrewControllerTest < ActionDispatch::IntegrationTest
  setup do
    host! "example.com"
  end

  test "personal page renders the deck for a user with 2026 shots" do
    user = create(:user, :premium)
    add_shots(user, 25)
    sign_in(user)

    get personal_yearly_brew_url(year: 2026)

    assert_response :success
    assert_select "[data-controller='yearly-brew-cards']"
    assert_select "button[data-action='yearly-brew-cards#share']", minimum: 1
    assert_includes response.body, "Enable coffee management"
    assert_includes response.body, "Coffee shelf card"
    assert_not_includes response.body, "days off roast"
    assert_includes response.body, "VISUALIZER10"
  end

  test "personal page prompts free users to go premium" do
    user = create(:user)
    add_shots(user, 3)
    sign_in(user)

    get personal_yearly_brew_url(year: 2026)

    assert_response :success
    assert_select "a[href='#{premium_index_path}']", text: "See Premium"
    assert_includes response.body, "count all 3 of your 2026 coffee shots"
    assert_includes response.body, "free accounts can only browse the last month"
  end

  test "personal page without 2026 shots shows the empty state" do
    user = create(:user)
    sign_in(user)

    get personal_yearly_brew_url(year: 2026)

    assert_response :success
    assert_select "[data-controller='yearly-brew-cards']", count: 0
    assert_includes response.body, "You didn't upload any shots in 2026"
  end

  test "personal page has no public page prompts" do
    [create(:user, :premium), create(:user, :public, :premium, :with_coffee_management)].each do |user|
      add_shots(user, 3)
      sign_in(user)

      get personal_yearly_brew_url(year: 2026)

      assert_response :success
      assert_not_includes response.body, "public page"
      assert_not_includes response.body, "profile public"
      assert_select "a[href='#{yearly_brew_path(user.slug, 2026)}']", count: 0 if user.slug
    end
  end

  test "the 2026 public URL redirects signed in visitors to their own page" do
    owner = create(:user, :public, :premium)
    add_shots(owner, 3)
    sign_in(create(:user))

    get "/yearly_brew/#{owner.slug}/2026"

    assert_redirected_to "/yearly_brew/2026"
  end

  test "the 2026 public URL redirects anonymous visitors to the home page" do
    owner = create(:user, :public, :premium)
    add_shots(owner, 3)

    get "/yearly_brew/#{owner.slug}/2026"

    assert_redirected_to root_path
  end

  test "a private user's 2025 public URL redirects" do
    owner = create(:user, :public, :premium)
    owner.update!(public: false)

    get "/yearly_brew/#{owner.slug}/2025"

    assert_redirected_to root_path
  end

  test "yearly_brew redirects to 2026" do
    get "/yearly_brew"
    assert_redirected_to "/yearly_brew/2026"

    get "/yearly_brew/some-slug"
    assert_redirected_to "/yearly_brew/some-slug/2025"
  end

  test "unknown slug sends signed in users to their own latest page" do
    sign_in(create(:user))

    get yearly_brew_url("nobody", 2026)

    assert_redirected_to "/yearly_brew/2026"
  end

  test "letter is live until the year ends" do
    seed_community(2026, [273] * 3781)
    seed_community(2025, [315] * 3178)
    sign_in(create(:user))

    travel_to Time.utc(2026, 12, 31, 23, 59) do
      get personal_yearly_brew_url(year: 2026)
    end

    assert_includes letter_text, "2026 isn't over yet, so these numbers keep updating until the end of the year. So far, you've uploaded 1.03 million shots, more than in all of 2025 (1 million). 3,781 of you have brewed, 19% more than in 2025, and plenty of you were new. Welcome! 👋 All time, that's 10.5k users and 4.75 million shots. I still can't quite believe it. 🤯"
  end

  test "letter is final and past tense from the moment the year ends" do
    seed_community(2026, [273] * 3781)
    seed_community(2025, [315] * 3178)
    sign_in(create(:user))

    travel_to Time.utc(2027, 1, 1) do
      get personal_yearly_brew_url(year: 2026)
    end

    assert_includes letter_text, "2026 was a big one: you uploaded 1.03 million shots, more than in all of 2025 (1 million). 3,781 of you brewed, 19% more than in 2025, and plenty of you were new. Welcome! 👋 All time, that's 10.5k users and 4.75 million shots. I still can't quite believe it. 🤯"
    assert_not_includes letter_text, "isn't over yet"
    assert_not_includes letter_text, "have brewed"
  end

  test "all time totals are never rounded up" do
    seed_community(2026, [273] * 3781, users: 10_999, shots: 4_999_999)
    sign_in(create(:user))

    get personal_yearly_brew_url(year: 2026)

    assert_includes letter_text, "10.9k users and 4.99 million shots"
  end

  test "brewer growth shows only when brewers grew" do
    seed_community(2025, [315] * 3178)
    sign_in(create(:user))

    {3500 => "10% more than in 2025", 3178 => nil, 3000 => nil}.each do |brewers, growth|
      seed_community(2026, [400] * brewers)

      [Time.utc(2026, 12, 1), Time.utc(2027, 1, 2)].each do |now|
        travel_to(now) { get personal_yearly_brew_url(year: 2026) }

        count = ActiveSupport::NumberHelper.number_to_delimited(brewers)
        verb = now.year == 2026 ? "have brewed" : "brewed"
        assert_includes letter_text, "more than in all of 2025 (1 million)"
        if growth
          assert_includes letter_text, "#{count} of you #{verb}, #{growth}, and plenty"
        else
          assert_includes letter_text, "#{count} of you #{verb}, and plenty"
          assert_not_includes letter_text, "% more than"
        end
      end
    end
  end

  test "letter links only the big updates and mentions both trips" do
    seed_community(2026, [273] * 3781)
    seed_community(2025, [315] * 3178)
    sign_in(create(:user))

    get personal_yearly_brew_url(year: 2026)

    links = css_select(".prose a").pluck("href")
    text = css_select(".prose").text.squish

    assert_equal %w[
      /updates/new-year-new-payment-processor-meticulous-support-and-much-more
      /updates/tasting-assessments
      /updates/a-richer-note-taking-experience
      /updates/bending-the-tables
      /premium
      https://banibeans.si/
    ], links
    %w[frozen-bags-hot-shots haunted-tables autumn-cleaning thai-ing-up-loose-ends tag-you-re-it].each { assert_not_includes response.body, it }
    assert_includes text, "through three weeks in Japan and two in Thailand"
    assert_not_includes text, "a month in Japan"
    assert_includes text, "52 GB to just 3 GB"
    assert_includes text, "See you in 2027!"
    assert_includes text, "VISUALIZER10"
    assert_includes text, "Miha"
  end

  test "2025 pages still render, including the public page for anonymous visitors" do
    user = create(:user, :public, :premium)
    create(:shot, user:, start_time: Time.utc(2025, 3, 1))
    sign_in(user)

    get personal_yearly_brew_url(year: 2025)
    assert_response :success

    delete session_url
    get yearly_brew_url(user.slug, 2025)
    assert_response :success
  end

  private

  def add_shots(user, count)
    rows = Array.new(count) { |index| {user_id: user.id, sha: SecureRandom.uuid, start_time: Time.utc(2026, 6, 1 + index, 8), created_at: Time.utc(2026, 6, 1 + index, 8), profile_title: "Profile #{index % 3}", bean_weight: "18", drink_weight: "36", duration: 28.0} }
    Shot.insert_all(rows) # rubocop:disable Rails/SkipsModelValidations
  end

  def seed_community(year, counts, users: 10_560, shots: 4_758_123)
    Rails.cache.write(["yearly_brew_community", "v2", year], {shot_counts: counts, all_time_users: users, all_time_shots: shots})
  end

  def letter_text
    css_select(".prose").text.squish
  end
end
