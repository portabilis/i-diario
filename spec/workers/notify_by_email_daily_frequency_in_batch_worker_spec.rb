require 'rails_helper'

RSpec.describe NotifyByEmailDailyFrequencyInBatchWorker, type: :worker do
  subject(:worker) { described_class.new }

  let(:entity) { Entity.find_by_domain('test.host') }
  let(:user) { create(:user) }
  let(:mail) { instance_double(ActionMailer::MessageDelivery) }
  let(:job_args) do
    ['Maria', 'professor@example.com', 'http://test.host/frequencies', ['20/10/2026', '21/10/2026'],
     '5º Ano A', 'Escola Teste']
  end
  let(:delivery_options) do
    { 'entity_id' => entity.id, 'user_id' => user.id, 'classroom_id' => 10 }
  end

  around(:each) do |example|
    entity.using_connection { example.run }
  end

  before do
    allow(ReceiptMailer).to receive(:notify_daily_frequency_in_batch_success).and_return(mail)
    allow(mail).to receive(:deliver_now)
    allow(described_class).to receive(:perform_in)
    allow(Honeybadger).to receive(:notify)
  end

  describe '#perform' do
    it 'delivers the confirmation email' do
      worker.perform(*job_args, delivery_options)

      expect(mail).to have_received(:deliver_now).once
      expect(described_class).not_to have_received(:perform_in)
    end

    context 'when the SMTP server times out' do
      before do
        allow(mail).to receive(:deliver_now).and_raise(Net::ReadTimeout)
      end

      it 'reschedules the delivery without raising nor notifying Honeybadger' do
        expect { worker.perform(*job_args, delivery_options) }.not_to raise_error

        expect(described_class).to have_received(:perform_in)
          .with(5.minutes, *job_args, hash_including('retry_count' => 1))
        expect(Honeybadger).not_to have_received(:notify)
      end

      context 'when the retries are exhausted' do
        let(:delivery_options) do
          { 'entity_id' => entity.id, 'user_id' => user.id, 'classroom_id' => 10, 'retry_count' => 5 }
        end

        it 'notifies the user who registered the frequency' do
          expect { worker.perform(*job_args, delivery_options) }
            .to change { user.system_notifications.count }.by(1)

          expect(user.system_notifications.last.description)
            .to include('5º Ano A', 'Escola Teste', '20/10/2026, 21/10/2026')
        end
      end
    end
  end
end
