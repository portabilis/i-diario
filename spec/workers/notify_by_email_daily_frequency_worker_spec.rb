require 'rails_helper'

RSpec.describe NotifyByEmailDailyFrequencyWorker, type: :worker do
  subject(:worker) { described_class.new }

  let(:entity) { Entity.find_by_domain('test.host') }
  let(:user) { create(:user) }
  let(:mail) { instance_double(ActionMailer::MessageDelivery) }
  let(:job_args) do
    ['Maria', 'professor@example.com', 'http://test.host/frequencies', '20/10/2026', '5º Ano A', 'Escola Teste']
  end
  let(:delivery_options) do
    { 'entity_id' => entity.id, 'user_id' => user.id, 'classroom_id' => 10 }
  end
  let(:received_contexts) { [] }

  around(:each) do |example|
    entity.using_connection { example.run }
  end

  before do
    allow(ReceiptMailer).to receive(:notify_daily_frequency_success).and_return(mail)
    allow(mail).to receive(:deliver_now)
    allow(described_class).to receive(:perform_in)
    allow(Honeybadger).to receive(:notify) do |_error, options = {}|
      received_contexts << options[:context]
    end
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

      it 'spaces the retries further on each attempt' do
        worker.perform(*job_args, delivery_options.merge('retry_count' => 2))

        expect(described_class).to have_received(:perform_in)
          .with(15.minutes, *job_args, hash_including('retry_count' => 3))
      end

      it 'also handles the timeout when opening the connection' do
        allow(mail).to receive(:deliver_now).and_raise(Net::OpenTimeout)

        expect { worker.perform(*job_args, delivery_options) }.not_to raise_error

        expect(described_class).to have_received(:perform_in)
          .with(5.minutes, *job_args, hash_including('retry_count' => 1))
      end
    end

    context 'when the retries are exhausted' do
      let(:delivery_options) do
        { 'entity_id' => entity.id, 'user_id' => user.id, 'classroom_id' => 10, 'retry_count' => 5 }
      end

      before do
        allow(mail).to receive(:deliver_now).and_raise(Net::ReadTimeout)
      end

      it 'notifies Honeybadger once without the email address' do
        worker.perform(*job_args, delivery_options)

        expect(Honeybadger).to have_received(:notify).once
        expect(received_contexts.last).to include(
          entity_id: entity.id,
          classroom_id: 10,
          dates: ['20/10/2026'],
          retry_count: 5
        )
        expect(received_contexts.last.values).not_to include('professor@example.com')
      end

      it 'notifies the user who registered the frequency' do
        expect { worker.perform(*job_args, delivery_options) }
          .to change { user.system_notifications.count }.by(1)

        notification = user.system_notifications.last

        expect(notification).to be_is_generic
        expect(notification.description).to include('5º Ano A', 'Escola Teste', '20/10/2026')
      end

      it 'does not reschedule the delivery' do
        worker.perform(*job_args, delivery_options)

        expect(described_class).not_to have_received(:perform_in)
      end

      # A descrição do aviso é renderizada com html_safe no sino, e o nome da turma e da escola
      # vêm da sincronização.
      context 'with markup in the names that came from the synchronization' do
        let(:job_args) do
          ['Maria', 'professor@example.com', 'http://test.host/frequencies', '20/10/2026',
           '5º Ano <b>A</b>', 'Escola & Cia']
        end

        it 'escapes the classroom and the unity before storing the notification' do
          worker.perform(*job_args, delivery_options)

          expect(user.system_notifications.last.description)
            .to include('5º Ano &lt;b&gt;A&lt;/b&gt;', 'Escola &amp; Cia')
        end
      end
    end

    context 'with a job enqueued before the delivery options existed' do
      before do
        allow(mail).to receive(:deliver_now).and_raise(Net::ReadTimeout)
      end

      it 'reschedules the delivery without the delivery options' do
        expect { worker.perform(*job_args) }.not_to raise_error

        expect(described_class).to have_received(:perform_in)
          .with(5.minutes, *job_args, hash_including('retry_count' => 1))
      end

      it 'reports the exhaustion without notifying anyone' do
        expect { worker.perform(*job_args, 'retry_count' => 5) }.not_to raise_error

        expect(Honeybadger).to have_received(:notify).once
        expect(SystemNotification.count).to eq(0)
      end
    end

    context 'when the error is not a timeout' do
      before do
        allow(mail).to receive(:deliver_now)
          .and_raise(Net::SMTPAuthenticationError.new('535 authentication failed'))
      end

      it 'lets the error reach the retries of the queue' do
        expect { worker.perform(*job_args, delivery_options) }
          .to raise_error(Net::SMTPAuthenticationError)
        expect(described_class).not_to have_received(:perform_in)
      end
    end
  end
end
