class AddQualityAssessmentToShots < ActiveRecord::Migration[8.1]
  def change
    add_column :shots, :fragrance_quality, :integer
    add_column :shots, :aroma_quality, :integer
    add_column :shots, :flavor_quality, :integer
    add_column :shots, :aftertaste_quality, :integer
    add_column :shots, :acidity_quality, :integer
    add_column :shots, :sweetness_quality, :integer
    add_column :shots, :mouthfeel_quality, :integer
    add_column :shots, :overall_quality, :integer
  end
end
