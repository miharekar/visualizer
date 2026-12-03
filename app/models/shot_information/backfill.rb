class ShotInformation
  module Backfill
    extend ActiveSupport::Concern

    BATCH_SIZE = 200
    CHECK_COUNTS = {checked: 0, missing: 0, mismatched: 0, fixed: 0}.freeze

    def backfill_remote
      with_lock { sync_remote if Shot.exists?(id: shot_id, parser: nil) }
    rescue ActiveRecord::RecordNotFound
      nil
    end

    def check_remote
      with_lock do
        status = remote_status
        upload_remote unless status == :ok
        status
      end
    rescue ActiveRecord::RecordNotFound
      :gone
    end

    class_methods do
      def backfill_later(partitions: 16)
        partitions.times { ShotDataBackfillJob.perform_later(*partition_bounds(it, partitions)) }
      end

      def backfill_now(from: nil, to: nil, after: nil, limit: BATCH_SIZE)
        window = ordered_in(from, to, after).limit(limit).pluck(:shot_id)
        pending = Shot.where(id: window, parser: nil).ids
        batch = where(shot_id: pending).to_a
        batch.each(&:backfill_remote)
        window.last if window.size == limit
      end

      def check_later(partitions: 16)
        partitions.times { ShotDataCheckJob.perform_later(*partition_bounds(it, partitions)) }
      end

      def check_now(from: nil, to: nil, after: nil, limit: BATCH_SIZE)
        batch = ordered_in(from, to, after).limit(limit).to_a
        counts = CHECK_COUNTS.dup
        batch.each do |information|
          status = information.check_remote
          next if status == :gone

          counts[:checked] += 1
          next if status == :ok

          counts[status] += 1
          counts[:fixed] += 1
        end
        [(batch.last.shot_id if batch.size == limit), counts]
      end

      private

      def ordered_in(from, to, after)
        scope = where(shot_id: from...to).order(:shot_id)
        after ? scope.where("shot_informations.shot_id > ?", after) : scope
      end

      def partition_bounds(index, partitions)
        [uuid_at(index, partitions), uuid_at(index + 1, partitions)]
      end

      def uuid_at(index, partitions)
        if index < partitions
          hex = (index * 2**128 / partitions).to_s(16).rjust(32, "0")
          [hex[0, 8], hex[8, 4], hex[12, 4], hex[16, 4], hex[20, 12]].join("-")
        end
      end
    end
  end
end
