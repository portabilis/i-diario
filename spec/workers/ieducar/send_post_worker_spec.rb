require 'rails_helper'

RSpec.describe Ieducar::SendPostWorker, type: :worker do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) { |example| entity.using_connection { example.run } }

  describe '#perform' do
    let(:configuration) do
      create(:ieducar_api_configuration, :with_api_security_token, url: 'https://ieducar.example.com')
    end
    let(:worker_batch) { create(:worker_batch, total_workers: 1) }
    let(:posting) do
      create(
        :ieducar_api_exam_posting,
        post_type: ApiPostingTypes::ABSENCE,
        status: ApiSynchronizationStatus::STARTED,
        ieducar_api_configuration: configuration,
        worker_batch: worker_batch
      )
    end
    let(:params) { { 'etapa' => 1, 'turma_id' => '4502', 'aluno_id' => '1234', 'faltas' => 3 } }
    let(:info) { {} }
    let(:queue) { 'exam_posting' }

    # Usa a subclasse concreta do rest-client: em produção é ela que chega com a mensagem
    # "500 Internal Server Error", e não o texto genérico da classe pai.
    def internal_server_error
      response = Struct.new(:code, :body, :headers).new(500, '{"message":"Server Error"}', {})

      RestClient::InternalServerError.new(response, 500)
    end

    context 'when the i-Educar answers 500 and there are retries left' do
      it 're-enqueues itself with a growing delay without notifying' do
        allow(RestClient::Request).to receive(:execute).and_raise(internal_server_error)
        scheduler = double(perform_in: true)

        expect(described_class).to receive(:set).with(queue: queue).and_return(scheduler)
        expect(Honeybadger).not_to receive(:notify)

        described_class.new.perform(entity.id, posting.id, params, info, queue, 3)

        expect(scheduler).to have_received(:perform_in).with(
          8.seconds, entity.id, posting.id, anything, info, queue, 4
        )
        expect(posting.reload.error_message).to be_nil
      end

      it 'completes the posting without notifying when the next attempt succeeds' do
        allow(described_class).to receive(:set).with(queue: queue).and_return(double(perform_in: true))
        allow(RestClient::Request).to receive(:execute).and_raise(internal_server_error)
        expect(Honeybadger).not_to receive(:notify)

        described_class.new.perform(entity.id, posting.id, params, info, queue, 0)

        allow(RestClient::Request).to receive(:execute).and_return(
          double(code: 201, body: '{"message":"Faltas gerais salvas com sucesso."}')
        )

        described_class.new.perform(entity.id, posting.id, params, info, queue, 1)

        expect(posting.reload.status).to eq(ApiSynchronizationStatus::COMPLETED)
      end
    end

    context 'when the i-Educar answers 500 until the retries run out' do
      it 'notifies once and shows the posting error' do
        allow(RestClient::Request).to receive(:execute).and_raise(internal_server_error)

        expect(described_class).not_to receive(:set)
        expect(Honeybadger).to receive(:notify).once

        expect {
          described_class.new.perform(
            entity.id, posting.id, params, info, queue, described_class::MAX_RETRY_COUNT
          )
        }.not_to raise_error

        expect(posting.reload.error_message).to eq(I18n.t('ieducar_api.error.messages.post_error'))
        expect(posting.reload.status).to eq(ApiSynchronizationStatus::ERROR)
      end
    end

    context 'when the connection to the i-Educar times out' do
      it 're-enqueues itself without notifying while there are retries left' do
        allow(RestClient::Request).to receive(:execute).and_raise(RestClient::Exceptions::OpenTimeout)
        scheduler = double(perform_in: true)

        expect(described_class).to receive(:set).with(queue: queue).and_return(scheduler)
        expect(Honeybadger).not_to receive(:notify)

        described_class.new.perform(entity.id, posting.id, params, info, queue, 0)

        expect(scheduler).to have_received(:perform_in).with(
          2.seconds, entity.id, posting.id, anything, info, queue, 1
        )
        expect(posting.reload.error_message).to be_nil
      end

      it 'notifies once and shows the posting error when the retries run out' do
        allow(RestClient::Request).to receive(:execute).and_raise(RestClient::Exceptions::OpenTimeout)

        expect(described_class).not_to receive(:set)
        expect(Honeybadger).to receive(:notify).once

        expect do
          described_class.new.perform(
            entity.id, posting.id, params, info, queue, described_class::MAX_RETRY_COUNT
          )
        end.not_to raise_error

        expect(posting.reload.error_message).to eq(I18n.t('ieducar_api.error.messages.post_error'))
        expect(posting.reload.status).to eq(ApiSynchronizationStatus::ERROR)
      end
    end

    context 'when a Job exhausts the Sidekiq retries' do
      it 'notifies once and shows the posting error' do
        failure = StandardError.new('falha permanente')
        msg = { 'args' => [entity.id, posting.id, params, info, queue, 0] }

        expect(Honeybadger).to receive(:notify).once

        described_class.sidekiq_retries_exhausted_block.call(msg, failure)

        expect(posting.reload.error_message).to eq(I18n.t('ieducar_api.error.messages.post_error'))
        expect(posting.reload.status).to eq(ApiSynchronizationStatus::ERROR)
      end
    end
  end

  # Esta é a única linha do sistema que decide para qual endpoint da API v2 do i-Educar um envio de
  # faltas, notas ou pareceres vai: o tipo do envio e os campos do payload escolhem o cliente.
  describe '#api' do
    let(:posting) { create(:ieducar_api_exam_posting, post_type: post_type) }

    context 'when the payload is a general absence' do
      let(:post_type) { ApiPostingTypes::ABSENCE }
      # Chaves em String: é assim que o payload volta do round-trip JSON do Sidekiq.
      let(:params) do
        { 'etapa' => 1, 'turma_id' => '4502', 'aluno_id' => '1234', 'faltas' => 3 }
      end

      it 'uses the v2 client, built from the api configuration record' do
        expect(IeducarApi::PostGeneralAbsences).to receive(:new)
          .with(posting.ieducar_api_configuration)
          .and_call_original

        expect(subject.send(:api, posting, params)).to be_a(IeducarApi::PostGeneralAbsences)
      end
    end

    context 'when the payload is a per discipline absence' do
      let(:post_type) { ApiPostingTypes::ABSENCE }
      let(:params) do
        { 'etapa' => 1, 'turma_id' => '4502', 'aluno_id' => '1234', 'componente_id' => '9', 'faltas' => 3 }
      end

      it 'uses the v2 discipline client, built from the api configuration record' do
        expect(IeducarApi::PostDisciplineAbsences).to receive(:new)
          .with(posting.ieducar_api_configuration)
          .and_call_original

        expect(subject.send(:api, posting, params)).to be_a(IeducarApi::PostDisciplineAbsences)
      end
    end

    context 'when the payload is a flat score' do
      let(:params) do
        { 'etapa' => 1, 'turma_id' => '4502', 'aluno_id' => '1234', 'componente_id' => '9', 'nota' => '7.5' }
      end

      [
        ApiPostingTypes::NUMERICAL_EXAM,
        ApiPostingTypes::CONCEPTUAL_EXAM,
        ApiPostingTypes::SCHOOL_TERM_RECOVERY,
        ApiPostingTypes::FINAL_RECOVERY
      ].each do |score_type|
        context "for #{score_type}" do
          let(:post_type) { score_type }

          it 'uses the v2 scores client, built from the api configuration record' do
            expect(IeducarApi::PostScores).to receive(:new)
              .with(posting.ieducar_api_configuration)
              .and_call_original

            expect(subject.send(:api, posting, params)).to be_a(IeducarApi::PostScores)
          end
        end
      end
    end

    context 'when the payload is a flat descriptive exam' do
      let(:post_type) { ApiPostingTypes::DESCRIPTIVE_EXAM }

      # O tipo de parecer sai dos campos: os anuais não têm etapa, e os gerais não têm componente.
      {
        { 'etapa' => 1 } => IeducarApi::PostOpinionsByStep,
        { 'etapa' => 1, 'componente_id' => '9' } => IeducarApi::PostOpinionsByStepAndDiscipline,
        {} => IeducarApi::PostOpinionsByYear,
        { 'componente_id' => '9' } => IeducarApi::PostOpinionsByYearAndDiscipline
      }.each do |fields, api_class|
        it "uses #{api_class.name.demodulize} for #{fields.keys.inspect}" do
          params = { 'turma_id' => '4502', 'aluno_id' => '1234', 'parecer' => 'Texto' }.merge(fields)

          expect(subject.send(:api, posting, params)).to be_a(api_class)
        end
      end
    end
  end
end
