class NotifyByEmailDailyFrequencyInBatchWorker
  include Sidekiq::Worker
  include DailyFrequencyEmailDelivery

  sidekiq_options queue: :send_emails,
                  lock: :until_and_while_executing,
                  on_conflict: { client: :log, server: :log }

  def perform(name, email, url, dates, classroom, unity, delivery_options = {})
    deliver_confirmation(
      job_args: [name, email, url, dates, classroom, unity],
      delivery_options: delivery_options,
      classroom: classroom,
      unity: unity,
      dates: dates
    ) do
      ReceiptMailer.notify_daily_frequency_in_batch_success(name, email, url, dates, classroom, unity).deliver_now
    end
  end
end
