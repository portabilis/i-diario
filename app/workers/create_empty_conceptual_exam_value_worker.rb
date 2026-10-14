class CreateEmptyConceptualExamValueWorker
  include Sidekiq::Worker

  sidekiq_options lock: :until_and_while_executing,
                  on_conflict: { client: :log, server: :reject },
                  queue: :low

  # O valor vazio é por avaliação do aluno e disciplina: jobs de professores diferentes da mesma
  # turma, série e disciplina criam as mesmas linhas, e por isso o professor fica fora da trava.
  def self.lock_args(args)
    entity_id, classroom_id, _teacher_id, grade_id, discipline_id = args

    [entity_id, classroom_id, grade_id, discipline_id]
  end

  def perform(entity_id, classroom_id, teacher_id, grade_id, discipline_id)
    Entity.find(entity_id).using_connection do
      ConceptualExamValueCreator.create_empty_by(classroom_id, teacher_id, grade_id, discipline_id)
    end
  end
end
