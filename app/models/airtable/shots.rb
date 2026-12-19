module Airtable
  class Shots < Base
    DB_TABLE_NAME = :shots
    TABLE_NAME = "Shots".freeze
    TABLE_DESCRIPTION = "Shots from Visualizer".freeze
    STANDARD_FIELDS = %w[
      espresso_enjoyment profile_title duration barista bean_weight drink_weight grinder_model grinder_setting
      bean_brand bean_type roast_date roast_level drink_tds drink_ey bean_notes espresso_notes private_notes
      fragrance aroma flavor aftertaste acidity bitterness sweetness mouthfeel
      fragrance_quality aroma_quality flavor_quality aftertaste_quality acidity_quality sweetness_quality mouthfeel_quality overall_quality
    ].index_by { it.to_s.humanize }
    OUTBOUND_ONLY_FIELDS = %w[bean_notes espresso_notes private_notes].index_by { it.humanize }.freeze
    INBOUND_FIELDS = STANDARD_FIELDS.except(*OUTBOUND_ONLY_FIELDS.keys).freeze
    FIELD_OPTIONS = {
      "espresso_enjoyment" => {type: "number", options: {precision: 0}},
      "duration" => {type: "duration", options: {durationFormat: "h:mm:ss.SS"}},
      "bean_notes" => {type: "richText"},
      "espresso_notes" => {type: "richText"},
      "private_notes" => {type: "richText"},
      "fragrance" => {type: "number", options: {precision: 0}},
      "aroma" => {type: "number", options: {precision: 0}},
      "flavor" => {type: "number", options: {precision: 0}},
      "aftertaste" => {type: "number", options: {precision: 0}},
      "acidity" => {type: "number", options: {precision: 0}},
      "bitterness" => {type: "number", options: {precision: 0}},
      "sweetness" => {type: "number", options: {precision: 0}},
      "mouthfeel" => {type: "number", options: {precision: 0}},
      "fragrance_quality" => {type: "number", options: {precision: 0}},
      "aroma_quality" => {type: "number", options: {precision: 0}},
      "flavor_quality" => {type: "number", options: {precision: 0}},
      "aftertaste_quality" => {type: "number", options: {precision: 0}},
      "acidity_quality" => {type: "number", options: {precision: 0}},
      "sweetness_quality" => {type: "number", options: {precision: 0}},
      "mouthfeel_quality" => {type: "number", options: {precision: 0}},
      "overall_quality" => {type: "number", options: {precision: 0}}
    }.freeze

    private

    def prepare_related_tables
      return unless user.coffee_management_enabled?

      [Roasters, CoffeeBags].each { |klass| klass.new(user) }
    end

    def table_fields
      @table_fields ||= begin
        static = [
          {name: "ID", type: "singleLineText"},
          {name: "URL", type: "url"},
          {name: "Image", type: "multipleAttachments"},
          {name: "Start time", type: "dateTime", options: {timeZone: "client", dateFormat: {name: "local"}, timeFormat: {name: "24hour"}}},
          {name: "Tags", type: "multipleSelects", options: {choices: user.tags.pluck("name").map { {name: it} }}}
        ]
        coffee_management = user.coffee_management_enabled? ? [{name: "Coffee Bag", type: "multipleRecordLinks", options: {linkedTableId: airtable_info.tables[CoffeeBags::TABLE_NAME]["id"]}}] : []
        standard = STANDARD_FIELDS.map { |name, attribute| {name:, **(FIELD_OPTIONS[attribute] || {type: "singleLineText"})} }
        metadata = user.shot_metadata_fields.map { |field| {name: field, type: "singleLineText"} }

        static + coffee_management + standard + metadata
      end.map(&:deep_stringify_keys)
    end

    def prepare_record(shot)
      fields = {
        "ID" => shot.id,
        "URL" => shot_url(shot),
        "Start time" => shot.start_time,
        "Tags" => shot.tags.pluck(:name)
      }

      if user.coffee_management_enabled? && shot.coffee_bag.present?
        upload_coffee_bag_to_airtable(shot) unless shot.coffee_bag.airtable_id
        fields["Coffee Bag"] = [shot.coffee_bag.airtable_id]
      end

      INBOUND_FIELDS.each { |name, attribute| fields[name] = shot.public_send(attribute) }
      OUTBOUND_ONLY_FIELDS.each { |name, attribute| fields[name] = shot.rich_text_plain_text(attribute) }
      user.shot_metadata_fields.each { |field| fields[field] = shot.metadata[field].to_s }
      fields["Image"] = [{url: shot.image.url(disposition: "attachment"), filename: shot.image.filename.to_s}] if shot.image.attached?
      data = {fields: fields.compact}
      data[:typecast] = true if fields["Tags"].present?
      data
    end

    def update_local_record(shot, record, updated_at)
      shot.assign_attributes(record["fields"].slice(*INBOUND_FIELDS.keys).transform_keys { |key| INBOUND_FIELDS[key] })
      shot.skip_airtable_sync = true
      shot.updated_at = updated_at
      shot.metadata = user.shot_metadata_fields.index_with { |f| record["fields"][f] }
      shot.tag_list = Array(record["fields"]["Tags"]).join(",")
      if user.coffee_management_enabled?
        bag_airtable_id = Array(record["fields"]["Coffee Bag"]).first
        shot.coffee_bag_id = bag_airtable_id.present? ? user.coffee_bags.find_by(airtable_id: bag_airtable_id)&.id : nil
        shot.skip_airtable_sync = false if shot.coffee_bag_id_changed?
      end
      shot.save!
    end

    def upload_coffee_bag_to_airtable(shot)
      CoffeeBags.new(user).upload(shot.coffee_bag)
      shot.coffee_bag.reload
    end
  end
end
