class CoffeeBag < ApplicationRecord
  include Airtablable
  include Squishable
  include SanitizedRichText
  include VariableImageAttachment

  performs :refresh_shot_values

  DISPLAY_ATTRIBUTES = %w[roast_level country region farm farmer variety elevation processing harvest_time quality_score tasting_notes place_of_purchase].freeze

  belongs_to :roaster, touch: true
  belongs_to :canonical_coffee_bag, optional: true
  has_one :user, through: :roaster
  has_many :shots, dependent: :nullify
  has_sanitized_rich_text :notes

  has_one_attached :image do |attachable|
    attachable.variant :thumb, resize_to_limit: [200, 200], format: :jpeg, saver: {strip: true}
    attachable.variant :display, resize_to_limit: [1000, 500], format: :jpeg, saver: {strip: true}
  end

  validates :name, presence: true, uniqueness: {scope: %i[roaster_id roast_date], case_sensitive: false} # rubocop:disable Rails/UniqueValidationWithoutIndex
  validates_variable_image :image
  validate :defrosted_date_after_frozen_date

  after_save_commit :refresh_shot_values_later, if: -> { saved_changes.keys.intersect?(%w[name roast_date roast_level roaster_id canonical_coffee_bag_id]) }

  scope :filter_by_name, ->(name) { where("LOWER(coffee_bags.name) = ?", name.downcase.squish) }
  scope :active, -> { where(archived_at: nil) }
  scope :archived, -> { where.not(archived_at: nil) }
  scope :by_roast_date, -> { order("roast_date DESC NULLS LAST") }
  scope :by_name, -> { order(:name) }
  scope :by_brewability, -> {
    order(Arel.sql(<<~SQL.squish))
      CASE
      WHEN archived_at IS NOT NULL THEN 2
      WHEN frozen_date IS NOT NULL AND defrosted_date IS NULL THEN 1
      ELSE 0
      END
    SQL
  }
  scope :selectable_for, ->(shots) {
    active.or(where(id: shots.map(&:coffee_bag_id))).includes(:roaster).by_brewability.by_roast_date.by_name
  }

  squishes(*%i[country elevation farm farmer harvest_time name processing quality_score region roast_level url variety tasting_notes place_of_purchase])

  def self.for_roaster_by_name_and_date(roaster, name, roast_date, **create_attrs)
    where(roaster:).filter_by_name(name).where(roast_date:).first || create(name:, roaster:, roast_date:, **create_attrs)
  end

  def display_name
    roast_date.blank? ? name : "#{name} (#{roast_date.to_fs(:long)})"
  end

  def metadata
    super.presence || {}
  end

  def full_display_name
    details = []
    details << roast_date.to_fs(:long) if roast_date.present?
    details << "Archived" if archived?
    suffix = details.any? ? " (#{details.join(", ")})" : ""
    "#{name} - #{roaster.name}#{suffix}"
  end

  def duplicate(roast_date)
    dup.tap do |duplicate|
      duplicate.roast_date = roast_date
      duplicate.notes = notes.body
    end
  end

  def to_api_json
    attribute_names = CoffeeBag::DISPLAY_ATTRIBUTES + %w[id roaster_id canonical_coffee_bag_id name roast_date frozen_date defrosted_date url archived_at notes]
    attributes.slice(*attribute_names).tap do |json|
      json["notes"] = rich_text_html(:notes)
      json["image_url"] = image&.url if image.attached?
      json["metadata"] = metadata.presence
    end
  end

  def to_api_summary_json
    attributes.slice(*%w[id name roaster_id canonical_coffee_bag_id archived_at])
  end

  def archived?
    archived_at.present?
  end

  def freezer
    CoffeeBag::Freezer.new(self)
  end

  def in_freezer?
    freezer.state == :frozen
  end

  def archive
    if archived?
      errors.add(:base, "#{display_name} is already archived.")
      false
    else
      update(archived_at: Time.current)
    end
  end

  def restore
    if archived?
      update(archived_at: nil)
    else
      errors.add(:base, "#{display_name} isn't archived.")
      false
    end
  end

  def refresh_shot_values
    shots.find_each do
      it.refresh_coffee_bag_fields
      it.save!(validate: false)
    end
  end

  private

  def defrosted_date_after_frozen_date
    if frozen_date.blank? && defrosted_date.present?
      errors.add(:defrosted_date, "requires a frozen date")
    elsif frozen_date.present? && defrosted_date.present? && defrosted_date < frozen_date
      errors.add(:defrosted_date, "must be after frozen date")
    end
  end
end

# == Schema Information
#
# Table name: coffee_bags
# Database name: primary
#
#  id                      :uuid             not null, primary key
#  archived_at             :datetime
#  country                 :string
#  defrosted_date          :date
#  elevation               :string
#  farm                    :string
#  farmer                  :string
#  frozen_date             :date
#  harvest_time            :string
#  metadata                :jsonb
#  name                    :string           not null
#  notes                   :text
#  place_of_purchase       :string
#  processing              :string
#  quality_score           :string
#  region                  :string
#  roast_date              :date
#  roast_level             :string
#  tasting_notes           :string
#  url                     :string
#  variety                 :string
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  airtable_id             :string
#  canonical_coffee_bag_id :uuid
#  roaster_id              :uuid             not null
#
# Indexes
#
#  index_coffee_bags_on_airtable_id              (airtable_id)
#  index_coffee_bags_on_canonical_coffee_bag_id  (canonical_coffee_bag_id)
#  index_coffee_bags_on_roaster_id               (roaster_id)
#
# Foreign Keys
#
#  fk_rails_...  (canonical_coffee_bag_id => canonical_coffee_bags.id)
#  fk_rails_...  (roaster_id => roasters.id)
#
