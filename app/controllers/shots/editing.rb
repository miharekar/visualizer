module Shots
  module Editing
    private

    def update_shot_params
      params.expect(shot: Shot.editable_attributes(Current.user))
    end

    def apply_brewdata_updates
      return if params[:shot][:brewdata].blank?
      return if @shot.shot_data.blank?

      brewdata = @shot.shot_data.brewdata

      params[:shot][:brewdata].each do |path, value|
        group, key = path.to_s.split("/", 2)
        next if group.blank? || key.blank? || !value.is_a?(String)
        next unless brewdata[group].is_a?(Hash)
        next if brewdata[group][key].to_s == value

        @shot.shot_data_will_change!
        brewdata[group][key] = value
      end
    end
  end
end
