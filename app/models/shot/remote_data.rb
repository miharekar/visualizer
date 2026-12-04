class Shot
  module RemoteData
    extend ActiveSupport::Concern

    PRELOAD_THREADS = 8

    included do
      before_save :sync_shot_data_columns, if: :shot_data_changed?
      after_save :upload_shot_data, if: :shot_data_changed?
      after_commit :shot_data_saved
      after_destroy_commit :delete_shot_data_later
    end

    class_methods do
      def preload_shot_data(shots)
        pending = shots.select(&:parser)
        bodies = ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
          pending.each_slice(PRELOAD_THREADS).flat_map { |slice| slice.map { |shot| Thread.new { ShotData.download(shot.id) } }.map(&:value) }
        end

        pending.zip(bodies) { |shot, body| shot.load_shot_data(body) }
      end
    end

    def shot_data
      @shot_data ||= download_shot_data
    end

    def shot_data=(shot_data)
      shot_data.shot = self
      @shot_data = shot_data
      shot_data_will_change!
    end

    def shot_data_will_change!
      @shot_data_changed = true
    end

    def load_shot_data(body)
      @shot_data = ShotData.build(self, body)
    end

    def beanconqueror?
      parser == Parsers::Beanconqueror.name
    end

    def reload(*)
      @shot_data = nil
      @shot_data_changed = false
      super
    end

    private

    def download_shot_data
      load_shot_data(ShotData.download(id)) if parser
    end

    def shot_data_changed?
      @shot_data_changed
    end

    def sync_shot_data_columns
      self.parser = shot_data.parser
      self.has_profile = shot_data.has_profile?
      self.updated_at = Time.current if persisted?
    end

    def upload_shot_data
      shot_data.upload
    end

    def shot_data_saved
      @shot_data_changed = false
    end

    def delete_shot_data_later
      ShotDataDeleteJob.perform_later(id)
    end
  end
end
