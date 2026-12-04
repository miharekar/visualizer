class Shot
  module RemoteData
    extend ActiveSupport::Concern

    PRELOAD_THREADS = 8

    class_methods do
      def information_cache_key(id)
        "shots/#{id}/information"
      end

      def preload_shot_data(shots)
        pending = shots.select(&:parser)
        bodies = pending.index_with { Rails.cache.read(information_cache_key(it.id), version: it.information_cache_version) }
        missing = pending.select { bodies[it].nil? }
        missing.zip(download_shot_data_bodies(missing)) do |shot, body|
          Rails.cache.write(information_cache_key(shot.id), body, version: shot.information_cache_version, compress: false)
          bodies[shot] = body
        end

        pending.each { it.load_shot_data(bodies[it]) }
      end

      private

      def download_shot_data_bodies(shots)
        ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
          shots.each_slice(PRELOAD_THREADS).flat_map { |slice| slice.map { |shot| Thread.new { ShotInformation.download_remote_body(shot.id) } }.map(&:value) }
        end
      end
    end

    def shot_data
      @shot_data ||= download_shot_data
    end

    def load_shot_data(body)
      @shot_data = ShotData.build(self, body)
    end

    def beanconqueror?
      parser == Parsers::Beanconqueror.name
    end

    def information_cache_version
      information_version || "0"
    end

    def reload(*)
      @shot_data = nil
      super
    end

    private

    def download_shot_data
      load_shot_data(Rails.cache.fetch(self.class.information_cache_key(id), version: information_cache_version, compress: false) { ShotInformation.download_remote_body(id) }) if parser
    end
  end
end
