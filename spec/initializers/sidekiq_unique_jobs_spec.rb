require 'rails_helper'

RSpec.describe 'config/initializers/sidekiq_unique_jobs.rb' do
  let(:server_client_chain) { Sidekiq::Middleware::Chain.new }
  let(:server_chain) { Sidekiq::Middleware::Chain.new }
  let(:client_chain) { Sidekiq::Middleware::Chain.new }
  let(:server_config) { double('sidekiq server config') }
  let(:client_config) { double('sidekiq client config') }

  before do
    allow(server_config).to receive(:client_middleware).and_yield(server_client_chain)
    allow(server_config).to receive(:server_middleware).and_yield(server_chain)
    allow(client_config).to receive(:client_middleware).and_yield(client_chain)
    allow(Sidekiq).to receive(:configure_server).and_yield(server_config)
    allow(Sidekiq).to receive(:configure_client).and_yield(client_config)
    allow(SidekiqUniqueJobs::Server).to receive(:configure)

    load Rails.root.join('config/initializers/sidekiq_unique_jobs.rb')
  end

  it 'registers the client middleware in the server and in the client' do
    expect(server_client_chain.exists?(SidekiqUniqueJobs::Middleware::Client)).to eq(true)
    expect(client_chain.exists?(SidekiqUniqueJobs::Middleware::Client)).to eq(true)
  end

  it 'registers the server middleware and the lock reaper' do
    expect(server_chain.exists?(SidekiqUniqueJobs::Middleware::Server)).to eq(true)
    expect(SidekiqUniqueJobs::Server).to have_received(:configure).with(server_config)
  end

  it 'keeps the locks disabled in the test environment' do
    expect(SidekiqUniqueJobs.config.enabled).to eq(false)
  end
end
