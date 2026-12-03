require "test_helper"

class SitemapsControllerTest < ActionDispatch::IntegrationTest
  setup { host! "example.com" }

  test "lists public pages, updates and public people for anonymous visitors" do
    update = Update.create!(title: "Sitemap update", published_at: Time.current, body: "<p>Hi</p>")
    Update.create!(title: "Unpublished draft", published_at: nil, body: "<p>Draft</p>")
    visible = create(:user, :public, name: "Visible Person")
    hidden = create(:user, name: "Hidden Person", public: false)
    disabled = create(:user, :public, name: "Disabled Person")
    create(:user, :public, name: "李")
    disabled_slug = disabled.slug
    disabled.update!(account_status: "disabled")

    get "/sitemap.xml"

    assert_response :success
    assert_equal "application/xml", response.media_type
    doc = Nokogiri::XML(response.body) { it.strict }
    locs = doc.remove_namespaces!.xpath("//url/loc").map(&:text)

    assert_includes locs, root_url
    assert_includes locs, privacy_url
    assert_includes locs, updates_url
    assert_includes locs, community_index_url
    assert_not(locs.any? { it.end_with?("/people/") })
    assert_not_empty doc.xpath("//url[loc='#{update_url(update.slug)}']/lastmod")
    assert_includes locs, update_url(update.slug)
    assert_not_includes locs, update_url("unpublished-draft")
    assert_includes locs, person_url(visible.slug)
    assert_not_includes locs, person_url(hidden.slug || hidden.id)
    assert_not_includes locs, person_url(disabled_slug)
  end

  test "only the plain sitemap.xml path matches" do
    get "/sitemap.xml.gz"

    assert_response :not_found
  end
end
