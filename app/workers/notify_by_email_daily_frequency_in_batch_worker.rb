class NotifyByEmailDailyFrequencyInBatchWorker
  include Sidekiq::Worker

  sidekiq_options queue: :send_emails,
                  retry: 8,
                  lock: :until_and_while_executing,
                  on_conflict: { client: :log, server: :log }

  def perform(name, email, url, dates, classroom, unity)
    ReceiptMailer.notify_daily_frequency_in_batch_success(name, email, url, dates, classroom, unity).deliver_now
  end
end
