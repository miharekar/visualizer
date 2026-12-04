class ShotInformation
  module Backfill
    extend ActiveSupport::Concern

    BATCH_SIZE = 200
    PARALLELISM = 8
    CHECK_COUNTS = {checked: 0, missing: 0, mismatched: 0, fixed: 0}.freeze

    def finalize_backfill(uploaded_payload, uploaded_body)
      with_lock do
        if remote_payload_json != uploaded_payload
          sync_remote
        else
          update_shot_columns(uploaded_body)
        end
      end
    rescue ActiveRecord::RecordNotFound
      self.class.delete_remote_now(shot_id)
    end

    def check_remote
      with_lock do
        status = remote_status
        sync_remote unless status == :ok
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
        payloads = batch.map(&:remote_payload_json)
        bodies = batch.map(&:remote_body)
        results = in_parallel(batch.map(&:shot_id).zip(bodies)) { |shot_id, body| upload_remote_body(shot_id, body) }
        batch.zip(payloads, bodies, results) { |information, payload, body, (_, error)| information.finalize_backfill(payload, body) unless error }
        raise_first_error(results)
        window.last if window.size == limit
      end

      def check_later(partitions: 16)
        partitions.times { ShotDataCheckJob.perform_later(*partition_bounds(it, partitions)) }
      end

      def check_now(from: nil, to: nil, after: nil, limit: BATCH_SIZE)
        batch = ordered_in(from, to, after).limit(limit).to_a
        counts = CHECK_COUNTS.dup
        payloads = batch.map(&:remote_payload_json)
        results = in_parallel(batch.map(&:shot_id)) { download_remote_payload(it) }
        batch.zip(payloads, results) do |information, payload, (remote, error)|
          next if error

          status = (payload == remote) ? :ok : information.check_remote
          next if status == :gone

          counts[:checked] += 1
          next if status == :ok

          counts[status] += 1
          counts[:fixed] += 1
        end
        raise_first_error(results)
        [(batch.last.shot_id if batch.size == limit), counts]
      end

      private

      def in_parallel(items)
        pool = Concurrent::FixedThreadPool.new(PARALLELISM)
        ActiveSupport::Dependencies.interlock.permit_concurrent_loads do
          futures = items.map { |item| Concurrent::Promises.future_on(pool, item) { |arg| Rails.application.executor.wrap { yield(arg) } } }
          futures.map { |future| _, value, error = future.result; [value, error] }
        ensure
          pool.shutdown
          pool.wait_for_termination
        end
      end

      def raise_first_error(results)
        error = results.filter_map(&:last).first
        raise error if error
      end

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
