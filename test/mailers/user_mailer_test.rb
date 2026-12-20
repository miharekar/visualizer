require "test_helper"

class UserMailerTest < ActionMailer::TestCase
  test "shot uploaded email includes one click unsubscribe headers" do
    user = create(:user, :premium, unsubscribed_from: [])
    shot = create(:shot, user:, profile_title: "Blooming Espresso")

    email = UserMailer.with(user:, shot:).shot_uploaded

    assert_equal [user.email], email.to
    assert_equal "See your new Blooming Espresso shot 👀", email.subject
    assert_includes email["List-Unsubscribe"].to_s, "/emails/unsubscribe?token="
    assert_equal "List-Unsubscribe=One-Click", email["List-Unsubscribe-Post"].to_s
    assert_includes email.body.to_s, "/shots/#{shot.id}"
  end

  test "developer lapse lists what stops working and when" do
    user = create(:user, premium_expires_at: Time.utc(2026, 6, 1))
    Doorkeeper::Application.create!(name: "My App", owner: user, redirect_uri: "https://example.com/cb")

    email = UserMailer.with(user:, stage: "week").developer_lapse

    assert_equal [user.email], email.to
    assert_equal "Your Visualizer OAuth app pauses on June 15, 2026", email.subject
    assert_includes email.body.to_s, "My App"
    assert_not_includes email.body.to_s, "personal access token"
    assert_includes email.body.to_s, "/premium"
    assert_equal "Your Visualizer OAuth app is paused", UserMailer.with(user:, stage: "suspended").developer_lapse.subject

    Doorkeeper::Application.create!(name: "Second App", owner: user, redirect_uri: "https://example.com/cb")
    assert_equal "Your Visualizer OAuth apps pause on June 15, 2026", UserMailer.with(user:, stage: "week").developer_lapse.subject
    assert_equal "Your Visualizer OAuth apps are paused", UserMailer.with(user:, stage: "suspended").developer_lapse.subject
  end

  test "developer lapse is not delivered once the user renewed or has no apps" do
    user = create(:user, premium_expires_at: 2.days.ago)
    Doorkeeper::Application.create!(name: "My App", owner: user, redirect_uri: "https://example.com/cb")
    mail = UserMailer.with(user:, stage: "expired").developer_lapse

    user.update!(premium_expires_at: 1.month.from_now)
    assert_no_emails { mail.deliver_now }

    user.update!(premium_expires_at: 2.days.ago)
    user.oauth_applications.destroy_all
    assert_no_emails { UserMailer.with(user:, stage: "expired").developer_lapse.deliver_now }
  end

  test "newsletter includes announcement absolute URLs and broadcast unsubscribe headers" do
    user = create(:user)
    email = UserMailer.with(user:).newsletter
    document = Nokogiri::HTML5(email.body.decoded)

    assert_equal [user.email], email.to
    assert_equal "Is this Visualizer v5?", email.subject
    assert_equal "broadcast", email[:message_stream].value
    assert_includes email["List-Unsubscribe"].to_s, "/emails/unsubscribe?token="
    assert_equal "List-Unsubscribe=One-Click", email["List-Unsubscribe-Post"].to_s
    assert_equal ["Journal.", "Create shots.", "Instant Filters for everyone."], document.css("p > strong").map(&:text)
    assert document.at_css("a[href='https://visualizer.test/updates/bending-the-tables']")
    assert document.at_css("a[href='https://visualizer.test/profile/edit']")
    assert document.at_css("a[href='https://visualizer.test/premium#journal']")
    assert_match %r{\Ahttps://visualizer\.test/assets/premium/journal.*\.png\z}, document.at_css("img[alt^='Journal']")["src"]
    assert_empty document.css("a[href^='/'], img[src^='/']")
  end

  test "airtable base full email links to Journal and the update" do
    user = create(:user)
    email = UserMailer.with(user:).airtable_base_full
    document = Nokogiri::HTML5(email.body.decoded)

    assert_equal [user.email], email.to
    assert_equal "Your Airtable base is full", email.subject
    assert document.at_css("a[href='https://visualizer.test/updates/bending-the-tables']")
    assert document.at_css("a[href='https://visualizer.test/shots']")
    assert document.at_css("a[href='https://visualizer.test/profile/edit']")
    assert_nil document.at_css("a[href*='autumn-cleaning']")
  end

  test "oauth pkce email goes to the app owner and links the PKCE guide" do
    user = create(:user)
    Doorkeeper::Application.create!(name: "Coffee Companion", owner: user, redirect_uri: "https://example.com/callback")
    email = UserMailer.with(user:).oauth_pkce

    assert_equal [user.email], email.to
    assert_equal "PKCE support for your Visualizer OAuth app", email.subject
    assert_includes email.body.to_s, "Coffee Companion"
    assert_includes email.body.to_s, "https://doorkeeper.gitbook.io/guides/ruby-on-rails/pkce-flow"
  end

  test "yearly brew email shows stats and links to the cards" do
    user = create(:user, :premium)
    create(:shot, user:, start_time: Time.utc(2026, 3, 1), profile_title: "Adaptive", bean_brand: "Banibeans", bean_type: "Kenya", bean_weight: "18")
    create(:shot, user:, start_time: Time.utc(2026, 3, 2), profile_title: "Adaptive", bean_brand: "Banibeans", bean_type: "Kenya", bean_weight: "18")
    create(:shot, user:, start_time: Time.utc(2025, 3, 2))
    email = UserMailer.with(user:).yearly_brew
    document = Nokogiri::HTML5(email.body.decoded)
    text = document.text.squish

    assert_equal [user.email], email.to
    assert_equal "Extracted 2026: Your Year on Visualizer", email.subject
    assert_includes email["List-Unsubscribe"].to_s, "/emails/unsubscribe?token="
    assert_includes text, "Total shots this year: 2."
    assert_includes text, "1 more than last year."
    assert_includes text, "Top coffee: Banibeans Kenya."
    assert_includes text, "Kg of coffee ground: 0.04."
    assert document.at_css("a[href='https://visualizer.test/yearly_brew/2026']")
    assert document.at_css("a[href='https://banibeans.si/']")
    assert_includes text, "VISUALIZER10"
    assert_includes text, "Miha"
    assert_not_includes text, "Black Friday"
    assert_not_includes text, "2024"
    assert_includes text, "Your cards keep updating until the end of the year"
    assert_not_includes text, "couple of days"
    assert_not_includes text, "last second"
  end

  test "yearly brew email without shots is friendly and still links to the cards" do
    user = create(:user)
    email = UserMailer.with(user:).yearly_brew
    document = Nokogiri::HTML5(email.body.decoded)
    text = document.text.squish

    assert_includes text, "You haven't uploaded any shots this year."
    assert_not_includes text, "Total shots this year"
    assert document.at_css("a[href='https://visualizer.test/yearly_brew/2026']")
    assert_includes text, "VISUALIZER10"
    assert document.at_css("a[href='https://banibeans.si/']")
    assert_includes text, "most of December is still ahead"
    assert_not_includes text, "couple of days"
    assert_not_includes text, "last second"
  end

  test "yearly brew email is not delivered to opted out users" do
    user = create(:user, unsubscribed_from: ["yearly_brew"])

    assert_no_emails do
      perform_enqueued_jobs do
        UserMailer.with(user:).yearly_brew.deliver_later
      end
    end
  end

  test "newsletter is not delivered to opted out users" do
    user = create(:user, unsubscribed_from: ["newsletter"])

    assert_no_emails do
      perform_enqueued_jobs do
        UserMailer.with(user:).newsletter.deliver_later
      end
    end
  end
end
