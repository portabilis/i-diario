require 'rails_helper'

# O `Validator` da gem só é carregado por `sidekiq_unique_jobs/testing`, que faz monkeypatch global
# em `Sidekiq::Worker`; os validadores sozinhos bastam para o `validate_worker!` e não mexem na suíte.
require 'sidekiq_unique_jobs/lock/validator'
require 'sidekiq_unique_jobs/lock/client_validator'
require 'sidekiq_unique_jobs/lock/server_validator'

RSpec.describe 'sidekiq-unique-jobs options', type: :worker do
  locked_workers = [
    AutomaticAbsencePostingWorker, CreateEmptyConceptualExamValueWorker,
    DeleteDispensedExamsAndFrequenciesWorker, DeleteInvalidPresenceRecordWorker,
    DestroyDuplicatedGroupedLinksWorker, BaseSynchronizerWorker, SynchronizerBuilderEnqueueWorker,
    SynchronizerExecuterEnqueueWorker, IeducarExamPostingWorker, IeducarStudentTransferPostingWorker,
    IeducarSynchronizerWorker, InfrequencyTrackingNotifierWorker, LessonPlanAttachmentCopierWorker,
    NotifyByEmailDailyFrequencyInBatchWorker, NotifyByEmailDailyFrequencyWorker, PeriodUpdaterWorker,
    RemoveClosedYearsOnSelectedProfilesWorker, RemoveDailyNoteStudentsWorker,
    SchoolCalendarEventBatchManager::Base, SchoolDaysCounterWorker, SchoolTermTypeUpdaterWorker,
    BaseStudentDependenciesDiscarderWorker, StudentsUpdateUsesDifferentiatedExamRuleWorker,
    UniqueDailyFrequencyStudentsCreatorWorker, UpdateInfrequencyTrackingMaterializedViewsWorker,
    UserForStudentCreatorWorker
  ]

  locked_workers.each do |worker|
    it "declares a lock recognized by sidekiq-unique-jobs in #{worker}" do
      expect { SidekiqUniqueJobs.validate_worker!(worker.get_sidekiq_options) }.not_to raise_error
    end

    # Sem TTL a trava órfã fica no Redis para sempre; o exemplo passa pelo mesmo caminho que a gem
    # usa ao enfileirar, então também falha se o worker sobrescrever o prazo do config.
    it "expires the lock of #{worker} after seven days" do
      expect(SidekiqUniqueJobs::LockTTL.calculate('class' => worker.name)).to eq(7.days.to_i)
    end
  end

  it 'leaves no worker with the keys that sidekiq-unique-jobs 7 ignores' do
    files = Dir[Rails.root.join('app/**/*.rb')].select do |file|
      File.read(file).match?(/\bunique(_args)?:/)
    end

    expect(files).to be_empty
  end

  # No Sidekiq 6.5 a estratégia `reject` empilha o job no dead set sem `notify_failure: false`
  # (`OnConflict::Reject#kill_with_options?` compara arity > 1 com um método de arity -2), o death
  # handler da gem apaga o digest do job rejeitado, e esse digest é a trava :RUN do job que está
  # executando. O conflito de servidor descartado com log é o que mantém a trava de pé.
  it 'leaves no worker rejecting the server conflict to the dead set' do
    files = Dir[Rails.root.join('app/**/*.rb')].select do |file|
      File.read(file).match?(/server:\s*:reject/)
    end

    expect(files).to be_empty
  end
end
