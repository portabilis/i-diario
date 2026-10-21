require 'rails_helper'

RSpec.describe SidekiqUniqueJobsLocklessJobRequeuer do
  subject(:middleware) { described_class.new }

  let(:worker) { SchoolDaysCounterWorker.new }
  let(:job) { { 'class' => 'SchoolDaysCounterWorker', 'args' => [1, 2], 'jid' => 'abc123', 'queue' => 'low' } }

  before do
    allow(SidekiqUniqueJobs).to receive(:enabled?).and_return(true)
    allow(Sidekiq::Client).to receive(:push)
  end

  context 'when a locked worker job reaches the server without the client lock' do
    it 'pushes it back through the client middleware instead of running it' do
      ran = false

      middleware.call(worker, job, 'low') { ran = true }

      expect(ran).to eq(false)
      expect(Sidekiq::Client).to have_received(:push).with(job)
    end
  end

  context 'when the job went through the client middleware' do
    before { job['lock_digest'] = 'uniquejobs:digest' }

    it 'runs the job' do
      ran = false

      middleware.call(worker, job, 'low') { ran = true }

      expect(ran).to eq(true)
      expect(Sidekiq::Client).not_to have_received(:push)
    end
  end

  context 'when the worker does not declare a lock' do
    let(:worker_class) { Class.new { include Sidekiq::Worker } }

    it 'runs the job' do
      ran = false

      middleware.call(worker_class.new, job, 'low') { ran = true }

      expect(ran).to eq(true)
      expect(Sidekiq::Client).not_to have_received(:push)
    end
  end

  context 'when the locks are disabled' do
    before { allow(SidekiqUniqueJobs).to receive(:enabled?).and_return(false) }

    it 'runs the job' do
      ran = false

      middleware.call(worker, job, 'low') { ran = true }

      expect(ran).to eq(true)
    end
  end
end
