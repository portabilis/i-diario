# encoding: utf-8
require 'rails_helper'

RSpec.describe IeducarApiConfiguration, :type => :model do
  context "Associations" do
    it { should have_many :synchronizations }
  end

  context "Validations" do
    it { should validate_presence_of :url }
    it { should validate_presence_of :unity_code }

    it { should allow_value('http://ieducar.com.br', 'https://ieducar.com', 'https://10.0.0.1').for(:url) }
    it { should_not allow_value('ftp://ieducar.com').for(:url).
      with_message("formato de url inválido") }

    context 'on production' do
      before do
        Rails.stub_chain(:env, production?: true)
      end

      it { should validate_presence_of :token }
      it { should validate_presence_of :secret_token }
    end
  end

  describe ".current" do
    before(:all) do
      # At this point the fixtures where loaded
      IeducarApiConfiguration.destroy_all
    end

    context "when config wasn't made" do
      it "builds a new config" do
        expect(IeducarApiConfiguration.current).to be_new_record
      end
    end

    context "when there is a previous config" do
      it "returns existent config" do
        subject = IeducarApiConfiguration.create!(
          url: "http://ieducar.com",
          token: "asd",
          secret_token: "123asd",
          unity_code: "123"
        )

        expect(IeducarApiConfiguration.current).to eq subject
      end
    end
  end

  describe "#start_synchronization" do
    it "starts a synchronization with a given user" do
      allow(IeducarSynchronizerWorker).to receive_message_chain(:set, :perform_in).and_return(rand(999))

      user = create(:user)
      subject = create(:ieducar_api_configuration)

      sync = subject.start_synchronization(user, 1)

      expect(sync.status).to eq ApiSynchronizationStatus::STARTED
      expect(sync.author).to eq user
      expect(sync.job_id).to_not be_nil
      expect(sync.worker_batch).to be_present
    end

    it 'returns the synchronization already started without creating another one' do
      allow(IeducarSynchronizerWorker).to receive_message_chain(:set, :perform_in).and_return(rand(999))

      user = create(:user)
      configuration = create(:ieducar_api_configuration)
      started_synchronization = create(
        :ieducar_api_synchronization,
        ieducar_api_configuration: configuration,
        status: ApiSynchronizationStatus::STARTED
      )

      synchronization = configuration.start_synchronization(user, 1)

      expect(synchronization).to eq started_synchronization
      expect(IeducarApiSynchronization.where(status: ApiSynchronizationStatus::STARTED).count).to eq 1
    end

    context 'when two calls start a synchronization at the same time', concurrent: true do
      let!(:user) { create(:user) }
      let!(:configuration) { create(:ieducar_api_configuration) }
      let(:scheduled_worker) { double('scheduled worker') }

      before do
        allow(IeducarSynchronizerWorker).to receive(:set)
          .and_return(double('warm-up worker', perform_in: SecureRandom.hex(12)))

        # aquece o autoloader clássico (não é thread-safe) numa sincronização que não entra na disputa
        configuration.start_synchronization(user, 1)
                     .update_column(:status, ApiSynchronizationStatus::COMPLETED)
      end

      # A barreira segura cada leitura de "não existe sincronização iniciada" até que as duas tenham
      # lido. Sem a trava as duas leem vazio e as duas tentam criar: a segunda esbarra no índice
      # único. Com a trava a segunda nem chega a ler antes da primeira commitar, e a primeira
      # desiste da espera, quebrando a barreira para a segunda passar sem esperar.
      it 'returns the synchronization created by the first call instead of raising' do
        allow(scheduled_worker).to receive(:perform_in) { SecureRandom.hex(12) }
        allow(IeducarSynchronizerWorker).to receive(:set).and_return(scheduled_worker)

        barrier = Concurrent::CyclicBarrier.new(2)
        allow(IeducarApiSynchronization).to receive(:started).and_wrap_original do |original|
          original.call.load.tap { barrier.wait(1) }
        end

        results = Concurrent::Array.new
        errors = Concurrent::Array.new

        threads = 2.times.map do
          Thread.new do
            ActiveRecord::Base.connection_pool.with_connection do
              configuration_in_thread = IeducarApiConfiguration.find(configuration.id)
              results << configuration_in_thread.start_synchronization(user, 1)
            end
          rescue StandardError => e
            errors << e
          end
        end
        threads.each(&:join)

        expect(errors).to be_empty
        expect(results.map(&:id).uniq.size).to eq 1
        expect(IeducarApiSynchronization.where(status: ApiSynchronizationStatus::STARTED).count).to eq 1
        expect(scheduled_worker).to have_received(:perform_in).once
      end
    end
  end

  describe "#to_api" do
    it "returns config to be used in the api" do
      url = "http://teste.com.br"
      token = "8IOwGIjiHvbeTklgwo10yVLgwDhhvs"
      secret_token = "5y8cfq31oGvFdAlGMCLIeSKdfc8pUC"
      unity_code = "123"

      subject.url = url
      subject.token = token
      subject.secret_token = secret_token
      subject.unity_code = unity_code

      expect(subject.to_api).to eq({
        url: url,
        access_key: token,
        secret_key: secret_token,
        unity_id: unity_code
      })
    end
  end
end
