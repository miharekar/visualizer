class Shot < ApplicationRecord
  prepend MemoWise
  include ShotPresenter
  include Airtablable
  include RemoteData
  include Jsonable
  include DateParseable
  include SanitizedRichText
  include VariableImageAttachment

  TASTING_ASSESSMENT_ATTRIBUTES = %i[fragrance aroma flavor aftertaste acidity bitterness sweetness mouthfeel].freeze
  QUALITY_ASSESSMENT_ATTRIBUTES = %i[fragrance_quality aroma_quality flavor_quality aftertaste_quality acidity_quality sweetness_quality mouthfeel_quality overall_quality].freeze
  LIST_ATTRIBUTES = %i[id user_id start_time updated_at profile_title bean_weight drink_weight drink_tds drink_ey espresso_enjoyment barista bean_brand bean_type duration grinder_model grinder_setting].freeze

  belongs_to :user, optional: true, touch: true
  belongs_to :coffee_bag, optional: true
  belongs_to :canonical_coffee_bag, optional: true
  has_many :shared_shots, dependent: :destroy
  has_many :shot_tags, dependent: :destroy
  has_many :tags, through: :shot_tags
  has_sanitized_rich_text :bean_notes
  has_sanitized_rich_text :espresso_notes
  has_sanitized_rich_text :private_notes

  has_one_attached :image do |attachable|
    attachable.variant :display, resize_to_limit: [1000, 500], format: :jpeg, saver: {strip: true}
    attachable.variant :thumb, resize_to_limit: [200, 200], format: :jpeg, saver: {strip: true}
  end

  validates :start_time, :sha, :user, presence: true
  validates :duration, numericality: {greater_than_or_equal_to: 0, less_than_or_equal_to: Float::MAX}, allow_nil: true, on: :manual_edit, if: -> { manual? && duration_came_from_user? }
  validates :espresso_enjoyment, numericality: {only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100}, allow_nil: true, on: :manual_edit, if: :espresso_enjoyment_came_from_user?
  validates(*TASTING_ASSESSMENT_ATTRIBUTES, numericality: {only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 15}, allow_nil: true)
  validates(*QUALITY_ASSESSMENT_ATTRIBUTES, numericality: {only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 9}, allow_nil: true)
  validates_variable_image :image
  validate :daily_limit, on: :create
  validate :coffee_bag_owned_by_user, if: -> { coffee_bag_id_changed? || user_id_changed? }

  normalizes(*QUALITY_ASSESSMENT_ATTRIBUTES, with: -> { it unless it.zero? })

  before_validation :refresh_coffee_bag_fields, if: -> { coffee_bag_id_changed? || canonical_coffee_bag_id_changed? }
  broadcasts_to ->(shot) { [shot.user, :shots] }, inserts_by: :prepend, locals: {user_override: true}
  after_commit :populate_dropdown_values, on: %i[create update]
  after_create_commit :send_web_push_notification
  after_create_commit :send_email_notification

  scope :visible, -> { where(public: true) }
  scope :visible_or_owned_by_id, ->(user_id) { user_id ? visible.or(where(user_id:)) : visible }
  scope :for_list, -> { select(LIST_ATTRIBUTES).includes(:user, :tags, image_attachment: :blob) }
  scope :by_start_time, -> { order(start_time: :desc) }
  scope :with_notes, -> { with_rich_text_bean_notes_and_embeds.with_rich_text_espresso_notes_and_embeds.with_rich_text_private_notes_and_embeds }

  def self.editable_attributes(user)
    allowed = [:profile_title, :barista, :bean_weight, :canonical_coffee_bag_id, *Parsers::Base::EXTRA_DATA_METHODS]
    allowed += [:image, :private_notes, *TASTING_ASSESSMENT_ATTRIBUTES, *QUALITY_ASSESSMENT_ATTRIBUTES, :tag_list, {tag_list: [], metadata: user.shot_metadata_fields}] if user.premium?
    allowed << :coffee_bag_id if user.coffee_management_enabled?
    allowed
  end

  def self.from_file(user, file_content)
    return Shot.new(user:) if file_content.blank?

    Parsers::Base.parser_for(file_content).build_shot(user)
  end

  def self.with_all_tag_slugs(slugs)
    slugs = Array(slugs).flat_map { it.to_s.split(",") }.map(&:strip).compact_blank.uniq
    return all if slugs.empty?

    where(id: ShotTag.joins(:tag).where(tags: {slug: slugs}).group(:shot_id).having("COUNT(DISTINCT tags.slug) = ?", slugs.size).select(:shot_id))
  end

  def self.search(query, user)
    query.to_s.split.reduce(all) do |shots, term|
      pattern = "%#{sanitize_sql_like(term)}%"
      matches = where(<<~SQL.squish, pattern:)
        profile_title ILIKE :pattern OR bean_brand ILIKE :pattern OR bean_type ILIKE :pattern
        OR grinder_model ILIKE :pattern OR espresso_notes ILIKE :pattern
        OR bean_notes ILIKE :pattern OR roast_date ILIKE :pattern
      SQL
      if user.premium?
        matches = matches.or(where("private_notes ILIKE ?", pattern))
        tags = user.tags.where("name ILIKE ?", pattern).select(:id)
        matches = matches.or(where(id: ShotTag.where(tag_id: tags).select(:shot_id)))
      end
      shots.merge(matches)
    end
  end

  def manual?
    sha.to_s.start_with?("manual:")
  end

  def metadata
    super.presence || {}
  end

  def refresh_coffee_bag_fields
    if coffee_bag
      self.bean_brand = coffee_bag&.roaster&.name
      self.bean_type = coffee_bag&.name
      self.roast_date = coffee_bag&.roast_date&.strftime(user.date_format_string)
      self.roast_level = coffee_bag&.roast_level
      self.canonical_coffee_bag_id = coffee_bag&.canonical_coffee_bag_id
    elsif canonical_coffee_bag
      self.bean_brand = canonical_coffee_bag&.canonical_roaster&.name
      self.bean_type = canonical_coffee_bag&.name
    end
  end

  def related_shots(limit: 15)
    return [self] unless user

    access = Current.access
    scope = user == Current.user ? access.personal_shots : access.profile_shots(user)
    query = scope.where.not(id:).limit(limit)
    query.where(start_time: start_time..).order(:start_time) + [self] + query.where(start_time: ..start_time).order(start_time: :desc)
  end

  def parsed_roast_date
    date_format_string = user&.date_format_string || User::DATE_FORMATS["dd.mm.yyyy"]
    parse_date(roast_date, date_format_string)
  end

  def iso8601_roast_date_time
    parsed_roast_date&.strftime("%Y-%m-%dT%H:%M:%SZ")
  end

  memo_wise def days_frozen
    coffee_bag.freezer.days(up_to: start_time.to_date) if coffee_bag
  end

  # SCA Standard 104-2024 cupping score, from the eight 1–9 impression of quality ratings, rounded to the nearest 0.25
  def quality_score
    ratings = QUALITY_ASSESSMENT_ATTRIBUTES.map { public_send(it) }
    ((0.65625 * ratings.sum + 52.75) * 4).round / 4.0 if ratings.all?
  end

  def tag_list=(value)
    return unless user.premium?

    names = Array(value).flat_map { it.to_s.split(",") }.map { it.squish.gsub(/[^\w\s-]/, "").downcase }.compact_blank.uniq
    tags_by_name = user.tags.where(name: names).index_by(&:name)
    selected_tags = names.map { |name| tags_by_name[name] || user.tags.create(name:) }
    self.tags = selected_tags.select(&:persisted?)
  end

  def tag_list
    names = tags.loaded? ? tags.map(&:name) : tags.pluck(:name)
    names.sort.join(",")
  end

  private

  def coffee_bag_owned_by_user
    errors.add(:coffee_bag, "must belong to the shot's owner") if coffee_bag_id.present? && (coffee_bag.nil? || coffee_bag.roaster.user_id != user_id)
  end

  def daily_limit
    limit = Access.new(user).daily_uploads
    return if limit.nil?
    return if self.class.where(user_id:).where(created_at: 24.hours.ago..).count < limit

    errors.add(:base, :over_daily_limit, message: "You've reached your daily limit of #{limit} shots. Please consider upgrading to a premium account.")
  end

  def send_web_push_notification
    user.push_subscriptions&.each do |push_subscription|
      WebPushJob.perform_later(push_subscription, title: "New Shot", body: "See your new #{profile_title} shot 👀", path: "/shots/#{id}")
    end
  end

  def send_email_notification
    return unless user.premium?
    return unless user.notify?(:shot_uploaded)

    UserMailer.with(user:, shot: self).shot_uploaded.deliver_later
  end

  def populate_dropdown_values
    values = saved_changes.slice(*DropdownValue::VALID_KINDS).transform_values(&:last).compact_blank
    PopulateDropdownValuesJob.perform_later(user:, values:) if values.any?
  end
end

# == Schema Information
#
# Table name: shots
# Database name: primary
#
#  id                      :uuid             not null, primary key
#  acidity                 :integer
#  acidity_quality         :integer
#  aftertaste              :integer
#  aftertaste_quality      :integer
#  aroma                   :integer
#  aroma_quality           :integer
#  barista                 :string
#  bean_brand              :string
#  bean_notes              :text
#  bean_type               :string
#  bean_weight             :string
#  bitterness              :integer
#  drink_ey                :string
#  drink_tds               :string
#  drink_weight            :string
#  duration                :float
#  espresso_enjoyment      :integer
#  espresso_notes          :text
#  flavor                  :integer
#  flavor_quality          :integer
#  fragrance               :integer
#  fragrance_quality       :integer
#  grinder_model           :string
#  grinder_setting         :string
#  has_profile             :boolean          default(FALSE), not null
#  metadata                :jsonb
#  mouthfeel               :integer
#  mouthfeel_quality       :integer
#  overall_quality         :integer
#  parser                  :string
#  private_notes           :text
#  profile_title           :string
#  public                  :boolean          default(FALSE), not null
#  roast_date              :string
#  roast_level             :string
#  sha                     :string           not null
#  start_time              :datetime         not null
#  sweetness               :integer
#  sweetness_quality       :integer
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  airtable_id             :string
#  canonical_coffee_bag_id :uuid
#  coffee_bag_id           :uuid
#  user_id                 :uuid
#
# Indexes
#
#  index_shots_on_airtable_id                     (airtable_id)
#  index_shots_on_bean_brand                      (bean_brand gin_trgm_ops) USING gin
#  index_shots_on_bean_notes                      (bean_notes gin_trgm_ops) USING gin
#  index_shots_on_bean_type                       (bean_type gin_trgm_ops) USING gin
#  index_shots_on_canonical_coffee_bag_id         (canonical_coffee_bag_id)
#  index_shots_on_coffee_bag_id                   (coffee_bag_id)
#  index_shots_on_created_at                      (created_at)
#  index_shots_on_created_at_where_public         (created_at) WHERE public
#  index_shots_on_espresso_notes                  (espresso_notes gin_trgm_ops) USING gin
#  index_shots_on_grinder_model                   (grinder_model gin_trgm_ops) USING gin
#  index_shots_on_profile_title                   (profile_title gin_trgm_ops) USING gin
#  index_shots_on_sha                             (sha)
#  index_shots_on_start_time                      (start_time)
#  index_shots_on_start_time_and_id_where_public  (start_time DESC,id DESC) WHERE public
#  index_shots_on_user_id_and_start_time          (user_id,start_time)
#
# Foreign Keys
#
#  fk_rails_...  (canonical_coffee_bag_id => canonical_coffee_bags.id)
#  fk_rails_...  (coffee_bag_id => coffee_bags.id)
#  fk_rails_...  (user_id => users.id)
#
