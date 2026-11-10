require 'rails_helper'

RSpec.describe NotifyByEmailDailyFrequencyInBatchWorker, type: :worker do
  subject(:worker) { described_class.new }

  let(:mail) { instance_double(ActionMailer::MessageDelivery) }
  let(:job_args) do
    ['Maria', 'professor@example.com', 'http://test.host/frequencies', ['20/10/2026', '21/10/2026'],
     '5º Ano A', 'Escola Teste']
  end

  before do
    allow(ReceiptMailer).to receive(:notify_daily_frequency_in_batch_success).and_return(mail)
  end

  it 'is retryable eight times' do
    expect(described_class).to be_retryable(8)
  end

  # O timeout do SMTP é falha passageira: quem reenvia é o retry da fila, e é dele que sai o
  # espaçamento entre as tentativas.
  it 'lets the timeout of the SMTP server reach the retry of the queue' do
    allow(mail).to receive(:deliver_now).and_raise(Net::OpenTimeout)

    expect { worker.perform(*job_args) }.to raise_error(Net::OpenTimeout)
  end
end
