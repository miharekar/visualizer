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
    assert_includes response.body, "free accounts only browse the last month"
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

  test "letter shows the final 2026 numbers and links the big updates" do
    sign_in(create(:user))

    get personal_yearly_brew_url(year: 2026)

    links = css_select(".prose a").pluck("href")
    text = css_select(".prose").text.squish

    assert_equal %w[
      /updates/new-year-new-payment-processor-meticulous-support-and-much-more
      /updates/tasting-assessments
      /updates/a-richer-note-taking-experience
      /updates/bending-the-tables
      /updates/pulling-2026-together
      /premium
      https://banibeans.si/
    ], links
    assert_includes text, "3,916 of you uploaded 1.12 million shots (24% more brewers than in 2025), and 3,701 new accounts"
    assert_includes text, "10,906 users and 4.84 million shots"
    assert_includes text, "52 GB to 3 GB"
    assert_includes text, "three weeks in Japan and two in Thailand"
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
end
