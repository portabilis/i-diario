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
  end

  it 'runs on the low queue, with bounded retries and no unique lock' do
    options = described_class.get_sidekiq_options

    expect(options).to include('queue' => :low, 'retry' => 10, 'dead' => false)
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

  it 'lets network errors reach Sidekiq' do
    stub_request(:post, batch_url).to_raise(Errno::ECONNREFUSED)

    expect { described_class.new.perform(event) }.to raise_error(Errno::ECONNREFUSED)
  end

  it 'drops the event when tracking was turned off after the enqueue' do
    allow(secrets).to receive(:posthog_api_key).and_return(nil)

    described_class.new.perform(event)

    expect(a_request(:any, //)).not_to have_been_made
  end
end
