require 'rails_helper'

RSpec.describe 'config/initializers/sidekiq_unique_jobs.rb' do
  let(:server_client_chain) { Sidekiq::Middleware::Chain.new }
  let(:server_chain) { Sidekiq::Middleware::Chain.new }
  let(:client_chain) { Sidekiq::Middleware::Chain.new }
  let(:death_handlers) { [] }
  let(:server_config) { double('sidekiq server config', death_handlers: death_handlers) }
  let(:client_config) { double('sidekiq client config') }
  let(:lifecycle_hooks) { {} }

  before do
    allow(server_config).to receive(:client_middleware).and_yield(server_client_chain)
    allow(server_config).to receive(:server_middleware).and_yield(server_chain)
    allow(server_config).to receive(:on) { |event, &block| lifecycle_hooks[event] = block }
    allow(client_config).to receive(:client_middleware).and_yield(client_chain)
    allow(Sidekiq).to receive(:configure_server).and_yield(server_config)
    allow(Sidekiq).to receive(:configure_client).and_yield(client_config)

    load Rails.root.join('config/initializers/sidekiq_unique_jobs.rb')
  end

  it 'registers the client middleware in the server and in the client' do
    expect(server_client_chain.exists?(SidekiqUniqueJobs::Middleware::Client)).to eq(true)
    expect(client_chain.exists?(SidekiqUniqueJobs::Middleware::Client)).to eq(true)
  end

  it 'registers the server middleware and the death handler that releases the lock of a dead job' do
    expect(server_chain.exists?(SidekiqUniqueJobs::Middleware::Server)).to eq(true)
    expect(death_handlers).to eq([SidekiqUniqueJobs::Server.death_handler])
  end

  it 'requeues the job that reached the queue without the client lock before the gem discards it' do
    expect(server_chain.map(&:klass).first(2))
      .to eq([SidekiqUniqueJobsLocklessJobRequeuer, SidekiqUniqueJobs::Middleware::Server])
  end

  it 'keeps the locks disabled in the test environment' do
    expect(SidekiqUniqueJobs.config.enabled).to eq(false)
  end

  it 'expires the locks after seven days and keeps the orphan reaper alive' do
    expect(SidekiqUniqueJobs.config.lock_ttl).to eq(7.days.to_i)
    expect(SidekiqUniqueJobs.config.reaper_resurrector_enabled).to eq(true)
  end

  it 'holds its own startup hook, not the one that reraises the v6 lock conversion failure' do
    expect(lifecycle_hooks.keys).to contain_exactly(:startup, :shutdown)
    expect(lifecycle_hooks[:startup].source_location.first).to end_with('config/initializers/sidekiq_unique_jobs.rb')
  end

  it 'keeps the boot alive when the v6 lock conversion fails' do
    allow(SidekiqUniqueJobs::UpgradeLocks).to receive(:call)
      .and_raise(Redis::CommandError.new("ERR wrong number of arguments for 'hmset' command"))
    allow(SidekiqUniqueJobs::Orphans::Manager).to receive(:start)
    allow(SidekiqUniqueJobs::Orphans::ReaperResurrector).to receive(:start)
    allow(Rails.logger).to receive(:error)

    expect { lifecycle_hooks[:startup].call }.not_to raise_error
    expect(SidekiqUniqueJobs::Orphans::Manager).to have_received(:start)
  end
end
