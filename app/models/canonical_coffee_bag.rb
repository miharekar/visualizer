class CanonicalCoffeeBag < ApplicationRecord
  MIN_TERM_LENGTH = 3
  DISPLAY_ATTRIBUTES = %w[name roast_level country region farmer variety elevation processing harvest_time tasting_notes].freeze

  belongs_to :canonical_roaster
  has_many :coffee_bags, dependent: :nullify
  has_many :shots, dependent: :nullify

  validates :loffee_labs_id, uniqueness: true, allow_nil: true

  def self.search(term)
    words = term.squish.split.reject { |w| w.length < MIN_TERM_LENGTH }
    return none if words.empty?

    scope = includes(:canonical_roaster).references(:canonical_roaster)
    words.each do |word|
      pattern = "%#{sanitize_sql_like(word)}%"
      scope = scope.where("unaccent(canonical_roasters.name) ILIKE unaccent(?)", pattern)
        .or(scope.where("unaccent(canonical_coffee_bags.name) ILIKE unaccent(?)", pattern))
    end
    scope
  end
end

# == Schema Information
#
# Table name: canonical_coffee_bags
# Database name: primary
#
#  id                   :uuid             not null, primary key
#  country              :string
#  elevation            :string
#  farmer               :string
#  harvest_time         :string
#  name                 :string
#  processing           :string
#  region               :string
#  roast_level          :string
#  tasting_notes        :string
#  url                  :string
#  variety              :string
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  canonical_roaster_id :uuid             not null
#  loffee_labs_id       :string
#
# Indexes
#
#  index_canonical_coffee_bags_on_canonical_roaster_id  (canonical_roaster_id)
#  index_canonical_coffee_bags_on_loffee_labs_id        (loffee_labs_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (canonical_roaster_id => canonical_roasters.id)
#
