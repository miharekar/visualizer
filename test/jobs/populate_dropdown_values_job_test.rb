require "test_helper"

class PopulateDropdownValuesJobTest < ActiveJob::TestCase
  test "without a user backfills every user and keeps hidden values hidden" do
    user = create(:user)
    other = create(:user)
    create(:shot, user:, grinder_model: "Niche", bean_brand: "Onyx")
    create(:shot, user: other, bean_type: "Geisha")
    DropdownValue.delete_all
    hidden = DropdownValue.create!(user:, kind: "grinder_model", value: "Niche", hidden_at: Time.current)

    PopulateDropdownValuesJob.perform_now

    assert_equal %w[Onyx], DropdownValue.where(user:, kind: "bean_brand").pluck(:value)
    assert_equal %w[Geisha], DropdownValue.where(user: other, kind: "bean_type").pluck(:value)
    assert_equal 1, DropdownValue.where(user:, kind: "grinder_model").count
    assert_predicate hidden.reload, :hidden_at?
  end

  test "with values inserts only those and keeps hidden values hidden" do
    user = create(:user)
    create(:shot, user:, bean_brand: "Onyx")
    DropdownValue.delete_all
    hidden = DropdownValue.create!(user:, kind: "grinder_model", value: "Niche", hidden_at: Time.current)

    PopulateDropdownValuesJob.perform_now(user:, values: {"grinder_model" => "Niche", "bean_type" => "Geisha"})

    assert_equal %w[Geisha], DropdownValue.where(user:, kind: "bean_type").pluck(:value)
    assert_empty DropdownValue.where(user:, kind: "bean_brand")
    assert_predicate hidden.reload, :hidden_at?
  end

  test "with only a user backfills that user's values" do
    user = create(:user)
    create(:shot, user:, bean_brand: "Onyx")
    DropdownValue.delete_all

    PopulateDropdownValuesJob.perform_now(user:)

    assert_equal %w[Onyx], DropdownValue.where(user:, kind: "bean_brand").pluck(:value)
  end
end
