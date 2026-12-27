class AirtableJob < ApplicationJob
  queue_as :default
  retry_on Airtable::TokenError, Airtable::DataError, Net::OpenTimeout, Net::ReadTimeout, attempts: 4, wait: :polynomially_longer

  rescue_from Airtable::DataError do |airtable_error|
    if airtable_error.matches_error_type?("RATE_LIMIT_REACHED") && executions < 5
      delay = executions**4
      delay_jitter = determine_jitter_for_delay(delay, self.class.retry_jitter)
      wait = delay + delay_jitter + 1.minute
      retry_job(wait:, queue: :low)
    elsif airtable_error.matches_error_type?("ROW_DOES_NOT_EXIST")
      ids = airtable_error.messages.filter_map { it[/\brec[A-Za-z0-9]{14}\b/] }
      if ids.any?
        AirtableCleanupJob.perform_later(airtable_error.user, ids)
        retry_job(wait: 1.minute) if executions < 3
      else
        Appsignal.report_error(airtable_error)
      end
    elsif airtable_error.matches_error_type?("DUPLICATE_TABLE_NAME") && executions < 3
      retry_job(wait: 1.minute)
    elsif airtable_error.matches_error_type?("TOO_MANY_RECORDS_IN_BASE")
      airtable_error.user.alert_airtable_base_full
    else
      Appsignal.report_error(airtable_error)
    end
  end
end
