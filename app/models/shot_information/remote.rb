class ShotInformation
  module Remote
    extend ActiveSupport::Concern

    COLUMNS = %w[data timeframe brewdata profile_fields extra].freeze

    included do
      after_save :sync_remote, if: :remote_changed?
      after_destroy_commit :delete_remote_later
    end

    class_methods do
      def remote_service
        ActiveStorage::Blob.services.fetch(Rails.configuration.x.shot_data_service)
      end

      def remote_key(shot_id)
        "shots/#{shot_id}"
      end

      def upload_remote_body(shot_id, body)
        remote_service.upload(remote_key(shot_id), StringIO.new(body), content_type: "application/gzip")
      end

      def download_remote_body(shot_id)
        remote_service.download(remote_key(shot_id))
      end

      def download_remote_payload(shot_id)
        JSON.parse(Zlib.gunzip(remote_service.download(remote_key(shot_id))))
      rescue ActiveStorage::FileNotFoundError
        nil
      end

      def delete_remote_now(shot_id)
        remote_service.delete(remote_key(shot_id))
      end
    end

    def remote_body
      Zlib.gzip(JSON.generate(remote_payload))
    end

    def remote_payload_json
      JSON.parse(JSON.generate(remote_payload))
    end

    def remote_status
      if remote_payload_json == JSON.parse(Zlib.gunzip(remote_service.download(remote_key)))
        :ok
      else
        :mismatched
      end
    rescue ActiveStorage::FileNotFoundError
      :missing
    end

    private

    def remote_changed?
      previously_new_record? || COLUMNS.any? { saved_change_to_attribute?(it) }
    end

    def sync_remote
      body = remote_body
      self.class.upload_remote_body(shot_id, body)
      update_shot_columns(body)
    end

    def update_shot_columns(body)
      version = SecureRandom.hex(8)
      Shot.where(id: shot_id).update_all(parser:, has_profile: has_profile?, information_version: version) # rubocop:disable Rails/SkipsModelValidations
      Rails.cache.write(Shot.information_cache_key(shot_id), body, version:, compress: false)
    end

    def delete_remote_later
      ShotDataDeleteJob.perform_later(shot_id)
    end

    def remote_service
      self.class.remote_service
    end

    def remote_key
      self.class.remote_key(shot_id)
    end

    def remote_payload
      COLUMNS.index_with { self[it] }
    end
  end
end
