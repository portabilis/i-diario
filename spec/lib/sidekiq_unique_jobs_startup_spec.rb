require 'rails_helper'

RSpec.describe SidekiqUniqueJobsStartup do
  before do
    allow(SidekiqUniqueJobs::UpdateVersion).to receive(:call)
    allow(SidekiqUniqueJobs::UpgradeLocks).to receive(:call)
    allow(SidekiqUniqueJobs::Orphans::Manager).to receive(:start)
    allow(SidekiqUniqueJobs::Orphans::ReaperResurrector).to receive(:start)
    allow(Honeybadger).to receive(:notify)
    allow(Rails.logger).to receive(:error)
  end

  it 'updates the version, converts the v6 locks and starts the orphan reaper' do
    described_class.call

    expect(SidekiqUniqueJobs::UpdateVersion).to have_received(:call)
    expect(SidekiqUniqueJobs::UpgradeLocks).to have_received(:call)
    expect(SidekiqUniqueJobs::Orphans::Manager).to have_received(:start)
    expect(SidekiqUniqueJobs::Orphans::ReaperResurrector).to have_received(:start)
  end

  context 'when a v6 lock expires between the SCAN and the HGETALL' do
    let(:error) { Redis::CommandError.new("ERR wrong number of arguments for 'hmset' command") }

    before do
      allow(SidekiqUniqueJobs::UpgradeLocks).to receive(:call).and_raise(error)
    end

    it 'does not abort the boot and still starts the orphan reaper' do
      expect { described_class.call }.not_to raise_error

      expect(SidekiqUniqueJobs::Orphans::Manager).to have_received(:start)
      expect(SidekiqUniqueJobs::Orphans::ReaperResurrector).to have_received(:start)
    end

    it 'reports the failure instead of swallowing it' do
      described_class.call

      expect(Rails.logger).to have_received(:error).with(/UpgradeLocks/)
      expect(Honeybadger).to have_received(:notify)
        .with(error, context: { sidekiq_unique_jobs_startup_step: 'UpgradeLocks' })
    end
  end

  context 'when the orphan reaper fails to start' do
    before do
      allow(SidekiqUniqueJobs::Orphans::Manager).to receive(:start)
        .and_raise(Redis::CannotConnectError.new('Error connecting to Redis'))
    end

    it 'keeps the boot alive and runs the remaining steps' do
      expect { described_class.call }.not_to raise_error

      expect(SidekiqUniqueJobs::Orphans::ReaperResurrector).to have_received(:start)
      expect(Honeybadger).to have_received(:notify)
        .with(an_instance_of(Redis::CannotConnectError),
              context: { sidekiq_unique_jobs_startup_step: 'Orphans::Manager.start' })
    end
  end
end
