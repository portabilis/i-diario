require 'rails_helper'

RSpec.describe SidekiqUniqueJobsLocklessJobRequeuer do
  subject(:middleware) { described_class.new }

  let(:worker) { SchoolDaysCounterWorker.new }
  let(:job) { { 'class' => 'SchoolDaysCounterWorker', 'args' => [1, 2], 'jid' => 'abc123', 'queue' => 'low' } }
  let(:queue_lock_held) { true }
  let(:locksmith) { instance_double(SidekiqUniqueJobs::Locksmith, locked?: queue_lock_held) }

  before do
    allow(SidekiqUniqueJobs).to receive(:enabled?).and_return(true)
    allow(SidekiqUniqueJobs::Locksmith).to receive(:new).with(job).and_return(locksmith)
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

  context 'when super_fetch recovers the job of a killed process, which released the queue lock' do
    let(:queue_lock_held) { false }

    before { job['lock_digest'] = 'uniquejobs:digest' }

    it 'pushes it back to retake the queue lock instead of letting the gem discard it' do
      ran = false

      middleware.call(worker, job, 'low') { ran = true }

      expect(ran).to eq(false)
      expect(Sidekiq::Client).to have_received(:push).with(job)
    end

    context 'when the worker locks until executing' do
      let(:worker) { AutomaticAbsencePostingWorker.new }

      it 'runs the job, because the gem runs it without the queue lock' do
        ran = false

        middleware.call(worker, job, 'critical') { ran = true }

        expect(ran).to eq(true)
        expect(Sidekiq::Client).not_to have_received(:push)
      end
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
