class NotifyByEmailDailyFrequencyInBatchWorker
  include Sidekiq::Worker

  sidekiq_options queue: :send_emails, lock: :until_and_while_executing

  def perform(name, email, url, dates, classroom, unity)
    ReceiptMailer.notify_daily_frequency_in_batch_success(name, email, url, dates, classroom, unity).deliver_now
  end
end
