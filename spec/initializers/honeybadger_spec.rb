require 'rails_helper'

RSpec.describe 'config/initializers/honeybadger.rb' do
  let(:initializer) { Rails.root.join('config/initializers/honeybadger.rb') }

  it 'sets the sidekiq attempt threshold of the booted application to 8' do
    expect(Honeybadger.config[:'sidekiq.attempt_threshold']).to eq(8)
  end

  context 'with the honeybadger.yml of the server and the environment variables' do
    let(:server_dir) { Dir.mktmpdir }
    let(:server_yml) { File.join(server_dir, 'honeybadger.yml') }
    let(:environment) do
      { 'HONEYBADGER_SIDEKIQ_ATTEMPT_THRESHOLD' => '3', 'HONEYBADGER_HOSTNAME' => 'app-server' }
    end
    let(:config) do
      Honeybadger::Config.new.load!(
        framework: { root: server_dir, env: 'production', 'config.path': server_yml },
        env: environment
      )
    end

    before do
      File.write(server_yml, { 'api_key' => 'fake-server-key', 'breadcrumbs' => { 'enabled' => true } }.to_yaml)
      allow(Honeybadger).to receive(:configure) { |&block| config.configure(&block) }
    end

    after { FileUtils.remove_entry(server_dir) }

    it 'reads the threshold of the environment until the initializer runs' do
      expect(config[:'sidekiq.attempt_threshold']).to eq(3)
    end

    it 'overrides only the threshold, keeping the values of the file and of the environment' do
      load initializer

      expect(config[:'sidekiq.attempt_threshold']).to eq(8)
      expect(config[:api_key]).to eq('fake-server-key')
      expect(config[:'breadcrumbs.enabled']).to eq(true)
      expect(config[:env]).to eq('production')
      expect(config[:hostname]).to eq('app-server')
    end
  end
end
