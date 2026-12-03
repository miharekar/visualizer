xml.instruct! :xml, version: "1.0", encoding: "UTF-8"
xml.urlset xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9" do
  [root_url, privacy_url, updates_url, community_index_url].each do |url|
    xml.url { xml.loc url }
  end

  @updates.each do |update|
    xml.url do
      xml.loc update_url(update.slug.presence || update.id)
      xml.lastmod update.updated_at.iso8601
    end
  end

  @people.each do |slug|
    xml.url { xml.loc person_url(slug) }
  end
end
