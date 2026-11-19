# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ProductAnalyticsWorker, type: :worker do
  let(:secrets) { Rails.application.secrets }
  let(:batch_url) { 'https://posthog.example.com/batch/' }
  let(:event) do
    {
      'event' => 'notas_lancadas',
      'distinct_id' => '0123456789abcdef0123456789abcdef',
      'uuid' => '6b1f3c2a-0d4e-4f5a-9b8c-7d6e5f4a3b2c',
      'timestamp' => '2017-03-01T12:00:00.000Z',
      'properties' => { 'entidade_id' => 1, 'turma_id' => 10 }
    }
  end

  before do
    allow(secrets).to receive(:posthog_api_key).and_return('phc_test')
    allow(secrets).to receive(:posthog_host).and_return('https://posthog.example.com')
    allow(secrets).to receive(:posthog_identity_secret).and_return('identity-secret')
    allow(secrets).to receive(:posthog_disabled_events).and_return(nil)
    allow(secrets).to receive(:posthog_enabled).and_return(true)
    allow(secrets).to receive(:posthog_environment).and_return(nil)
  end

  it 'runs on the low queue, with bounded retries and no unique lock' do
    options = described_class.get_sidekiq_options

    expect(options).to include('queue' => :low, 'retry' => 8, 'dead' => false)
    expect(options).not_to include('lock')
  end

  it 'posts the event to the batch endpoint with the project key' do
    request = stub_request(:post, batch_url)
              .with(
                body: { api_key: 'phc_test', batch: [event] }.to_json,
                headers: { 'Content-Type' => 'application/json' }
              )
              .to_return(status: 200, body: '{"status":"Ok"}')

    described_class.new.perform(event)

    expect(request).to have_been_requested.once
  end

  it 'raises on a non 2xx response so Sidekiq retries with the same uuid' do
    stub_request(:post, batch_url).to_return(status: 503).then.to_return(status: 200)

    expect { described_class.new.perform(event) }.to raise_error(described_class::DeliveryError, /503/)

    described_class.new.perform(event)

    expect(
      a_request(:post, batch_url).with { |req| JSON.parse(req.body)['batch'].first['uuid'] == event['uuid'] }
    ).to have_been_made.twice
  end

  it 'says why PostHog refused, without the project key' do
    stub_request(:post, batch_url).to_return(status: 401, body: '{"detail":"Invalid API key phc_test"}')

    expect { described_class.new.perform(event) }.to raise_error(described_class::DeliveryError) { |error|
      expect(error.message).to include('401', 'Invalid API key [chave]')
      expect(error.message).not_to include('phc_test')
    }
  end

  it 'points to the host setting when it has no scheme' do
    allow(secrets).to receive(:posthog_host).and_return('posthog.example.com')

    expect { described_class.new.perform(event) }.to raise_error(described_class::DeliveryError) { |error|
      expect(error.message).to include('posthog_host')
      expect(error.reason).to eq('configuracao')
    }
    expect(a_request(:any, //)).not_to have_been_made
  end

  # Sem os limites o Net::HTTP espera até 60 segundos em cada fase, com a thread da fila presa
  it 'bounds the connection and the read time' do
    http = nil
    allow(Net::HTTP).to receive(:new).and_wrap_original { |original, *arguments| http = original.call(*arguments) }
    stub_request(:post, batch_url).to_return(status: 200)

    described_class.new.perform(event)

    expect(http.open_timeout).to eq(described_class::OPEN_TIMEOUT)
    expect(http.read_timeout).to eq(described_class::READ_TIMEOUT)
  end

  it 'lets a timeout reach Sidekiq as an unavailable PostHog' do
    stub_request(:post, batch_url).to_timeout

    expect { described_class.new.perform(event) }.to raise_error(described_class::DeliveryError) { |error|
      expect(error.reason).to eq('indisponivel')
      expect(error.cause).to be_a(Net::OpenTimeout)
    }
  end

  it 'lets network errors reach Sidekiq as an unavailable PostHog' do
    stub_request(:post, batch_url).to_raise(Errno::ECONNREFUSED)

    expect { described_class.new.perform(event) }.to raise_error(described_class::DeliveryError) { |error|
      expect(error.reason).to eq('indisponivel')
      expect(error.cause).to be_a(Errno::ECONNREFUSED)
    }
  end

  it 'treats a malformed HTTP response as an unavailable PostHog' do
    stub_request(:post, batch_url).to_raise(Net::HTTPBadResponse)

    expect { described_class.new.perform(event) }.to raise_error(described_class::DeliveryError) { |error|
      expect(error.reason).to eq('indisponivel')
    }
  end

  # Uma pane longa do PostHog vira uma falha só no Honeybadger: o hook do before_notify
  # (config/initializers/honeybadger.rb) troca o agrupamento padrão pelo motivo do descarte.
  describe 'grouping in Honeybadger' do
    def notice_for(event_name, &stub)
      stub.call
      described_class.new.perform(event.merge('event' => event_name, 'uuid' => SecureRandom.uuid))
      raise 'o envio deveria ter falhado'
    rescue described_class::DeliveryError => e
      notice_of(e)
    end

    def notice_of(error)
      Honeybadger::Notice.new(Honeybadger.config, exception: error).tap do |notice|
        Honeybadger.config.before_notify_hooks.each { |hook| hook.call(notice) }
      end
    end

    it 'gives every event dropped by an outage the same fingerprint' do
      first = notice_for('notas_lancadas') { stub_request(:post, batch_url).to_return(status: 503, body: 'down') }
      second = notice_for('home_acessada') { stub_request(:post, batch_url).to_return(status: 502, body: 'bad gw') }
      third = notice_for('modulo_acessado') { stub_request(:post, batch_url).to_timeout }

      expect(first.fingerprint).to eq('product_analytics/entrega/indisponivel')
      expect([second.fingerprint, third.fingerprint]).to all(eq(first.fingerprint))
      expect(first.error_message).not_to eq(second.error_message)
    end

    it 'keeps a refusal apart from an outage' do
      refused = notice_for('notas_lancadas') { stub_request(:post, batch_url).to_return(status: 401) }
      outage = notice_for('notas_lancadas') { stub_request(:post, batch_url).to_return(status: 500) }

      expect(refused.fingerprint).to eq('product_analytics/entrega/recusado')
      expect(refused.fingerprint).not_to eq(outage.fingerprint)
    end

    it 'leaves the default grouping for other errors' do
      expect(notice_of(RuntimeError.new('outro erro')).fingerprint).to be_nil
    end
  end

  it 'drops a queued event outside production when sending is not turned on' do
    allow(secrets).to receive(:posthog_enabled).and_return(nil)

    described_class.new.perform(event)

    expect(a_request(:any, //)).not_to have_been_made
  end

  it 'drops the event when tracking was turned off after the enqueue' do
    allow(secrets).to receive(:posthog_api_key).and_return(nil)

    described_class.new.perform(event)

    expect(a_request(:any, //)).not_to have_been_made
  end

  it 'drops an event that was disabled after the enqueue and still sends the others' do
    allow(secrets).to receive(:posthog_disabled_events).and_return(%w[notas_lancadas])
    request = stub_request(:post, batch_url).to_return(status: 200)

    described_class.new.perform(event)
    described_class.new.perform(event.merge('event' => 'home_acessada'))

    expect(request).to have_been_requested.once
  end
end
