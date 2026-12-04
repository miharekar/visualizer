module Shots
  module Editing
    private

    def update_shot_params
      params.expect(shot: Shot.editable_attributes(Current.user))
    end

    def apply_brewdata_updates
      return if @shot.shot_data.blank?
      return if params[:shot][:brewdata].blank?

      params[:shot][:brewdata].each do |path, value|
        group, key = path.to_s.split("/", 2)
        next if group.blank? || key.blank?

        @shot.shot_data.brewdata[group][key] = value
      end

      @shot.shot_data = @shot.shot_data
      @shot.save
    end
  end
end
