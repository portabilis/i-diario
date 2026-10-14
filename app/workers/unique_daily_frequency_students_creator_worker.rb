class UniqueDailyFrequencyStudentsCreatorWorker
  include Sidekiq::Worker

  sidekiq_options lock: :until_and_while_executing,
                  queue: :low,
                  on_conflict: { client: :log, server: :reject }

  def perform(entity_id, classroom_id, frequency_date, teacher_id)
    Entity.find(entity_id).using_connection do
      UniqueDailyFrequencyStudentsCreator.create!(classroom_id, frequency_date, teacher_id)
    end
  end
end
