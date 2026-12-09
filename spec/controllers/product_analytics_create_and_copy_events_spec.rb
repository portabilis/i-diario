# frozen_string_literal: true

require 'rails_helper'

# Evento de uso das ações de criar, copiar e atualizar: sai do ramo de sucesso da ação e não sai quando
# o registro não é gravado. Fora dos exemplos que gravam de verdade, o save é o ponto controlado.

# O rescue_from do ApplicationController troca qualquer erro por um redirect. Com o erro relançado, o
# exemplo falha pela causa em vez de passar por um redirect que não veio do ramo testado.
RSpec.shared_context 'with a tracked teacher and controller errors raised' do
  include_context 'with a teacher tracked by product analytics'

  before { allow(controller).to receive(:error_generic) { |error| raise error } }
end

RSpec.shared_context 'with a recovery of the tracked teacher' do
  include_context 'with a tracked teacher and controller errors raised'

  let(:step) { classroom.calendar.classroom_steps.first }
  let(:recovery_diary_record_attributes) do
    { unity_id: unity.id, classroom_id: classroom.id, discipline_id: discipline.id, recorded_at: I18n.l(Date.current) }
  end
end

# A cópia responde por clone.js.erb nos dois ramos: o que distingue o sucesso é a mensagem e o evento.
RSpec.shared_examples 'a copy tracked by product analytics' do |form_class, source, event, type|
  include_context 'with a tracked teacher and controller errors raised'

  let(:clone_params) { { locale: 'pt-BR', "#{source}_cloner_form" => { "#{source}_id" => 1 } } }

  it 'tracks the copy' do
    allow_any_instance_of(form_class).to receive(:clone!).and_return(true)

    post :clone, xhr: true, params: clone_params

    expect(response).to have_http_status(:ok)
    expect(flash[:success]).to be_present
    expect_tracked(event, acao: 'copiado', tipo: type)
  end

  it 'does not track a copy that failed' do
    allow_any_instance_of(form_class).to receive(:clone!).and_return(false)

    post :clone, xhr: true, params: clone_params

    expect(response).to have_http_status(:ok)
    expect(flash[:success]).to be_nil
    expect_not_tracked(event)
  end
end

RSpec.describe ConceptualExamsController, type: :controller do
  include_context 'with a tracked teacher and controller errors raised'

  # A factory matricula o aluno na turma ao montar o lançamento, que só é gravado quando o exemplo pede.
  let(:conceptual_exam) do
    exam = build(
      :conceptual_exam, :with_student_enrollment_classroom, classroom: classroom, teacher_id: current_teacher.id
    )
    exam.conceptual_exam_values.build(discipline: discipline, value: 8)
    exam
  end

  def create_exam(value)
    post :create, params: {
      locale: 'pt-BR', commit: 'Salvar',
      conceptual_exam: {
        unity_id: unity.id, classroom_id: classroom.id, student_id: conceptual_exam.student_id,
        step_id: conceptual_exam.step_id, recorded_at: conceptual_exam.recorded_at,
        conceptual_exam_values_attributes: { '0' => { discipline_id: discipline.id, value: value } }
      }
    }
  end

  it 'tracks a new record as created' do
    expect { create_exam(8) }.to change(ConceptualExam, :count).by(1)

    expect(response).to redirect_to(conceptual_exams_path)
    expect_tracked(
      'notas_lancadas',
      tipo: 'conceitual', acao: 'criado', turma_id: classroom.id, etapa: conceptual_exam.step_number
    )
  end

  it 'tracks the record of the same student and step as updated' do
    conceptual_exam.save!
    saved_value = conceptual_exam.conceptual_exam_values.first

    expect { create_exam(9) }.to(change { saved_value.reload.value })

    expect(response).to redirect_to(conceptual_exams_path)
    expect(ConceptualExam.by_student_id(conceptual_exam.student_id).count).to eq(1)
    expect_tracked(
      'notas_lancadas',
      tipo: 'conceitual', acao: 'atualizado', turma_id: classroom.id, etapa: conceptual_exam.step_number
    )
  end
end

RSpec.describe DisciplineContentRecordsController, type: :controller do
  it_behaves_like 'a copy tracked by product analytics',
                  DisciplineContentRecordClonerForm, 'discipline_content_record',
                  'registro_de_conteudo_salvo', 'disciplina'
end

RSpec.describe KnowledgeAreaContentRecordsController, type: :controller do
  include_context 'with a tracked teacher and controller errors raised'

  it_behaves_like 'a copy tracked by product analytics',
                  KnowledgeAreaContentRecordClonerForm, 'knowledge_area_content_record',
                  'registro_de_conteudo_salvo', 'area_conhecimento'

  let(:knowledge_area_id) { discipline.knowledge_area_id }
  let(:knowledge_area_content_record) do
    content_record = create(:content_record, :with_contents, teacher: current_teacher, classroom: classroom)
    content_record.current_user = user

    KnowledgeAreaContentRecord.create!(
      content_record: content_record, knowledge_area_ids: [knowledge_area_id], teacher_id: current_teacher.id
    )
  end

  def create_record
    post :create, params: {
      locale: 'pt-BR',
      knowledge_area_content_record: {
        knowledge_area_ids: knowledge_area_id.to_s,
        content_record_attributes: {
          classroom_id: classroom.id, unity_id: unity.id, daily_activities_record: 'Atividade',
          record_date: Date.current, content_ids: [create(:content).id]
        }
      }
    }
  end

  def update_record(saved)
    allow_any_instance_of(KnowledgeAreaContentRecord).to receive(:save).and_return(saved)
    put :update, params: {
      locale: 'pt-BR', id: knowledge_area_content_record.id,
      knowledge_area_content_record: {
        knowledge_area_ids: knowledge_area_id.to_s,
        content_record_attributes: { id: knowledge_area_content_record.content_record_id }
      }
    }
  end

  it 'tracks the created content record with the class date' do
    expect { create_record }.to change(KnowledgeAreaContentRecord, :count).by(1)

    expect(response).to redirect_to(knowledge_area_content_records_path)
    expect_tracked(
      'registro_de_conteudo_salvo',
      acao: 'criado', tipo: 'area_conhecimento', turma_id: classroom.id, data_aula: Date.current
    )
  end

  it 'does not track a content record that was not created' do
    allow_any_instance_of(KnowledgeAreaContentRecord).to receive(:save).and_return(false)

    create_record

    expect(response).to render_template(:new)
    expect_not_tracked('registro_de_conteudo_salvo')
  end

  it 'tracks the updated content record' do
    update_record(true)

    expect(response).to redirect_to(knowledge_area_content_records_path)
    expect_tracked(
      'registro_de_conteudo_salvo',
      acao: 'atualizado', tipo: 'area_conhecimento',
      turma_id: knowledge_area_content_record.classroom_id,
      data_aula: knowledge_area_content_record.content_record.record_date
    )
  end

  it 'does not track a content record that was not updated' do
    update_record(false)

    expect(response).to render_template(:edit)
    expect_not_tracked('registro_de_conteudo_salvo')
  end
end

RSpec.describe DisciplineLessonPlansController, type: :controller do
  include_context 'with a tracked teacher and controller errors raised'

  it_behaves_like 'a copy tracked by product analytics',
                  DisciplineLessonPlanClonerForm, 'discipline_lesson_plan', 'plano_de_aula_salvo', 'disciplina'

  def create_plan(saved)
    allow_any_instance_of(DisciplineLessonPlan).to receive(:save).and_return(saved)
    allow(controller).to receive(:fetch_disciplines_by_classroom)
    post :create, params: {
      locale: 'pt-BR',
      discipline_lesson_plan: {
        discipline_id: discipline.id,
        lesson_plan_attributes: { classroom_id: classroom.id, start_at: Date.current, end_at: Date.current + 7.days }
      }
    }
  end

  it 'tracks the created lesson plan' do
    create_plan(true)

    expect(response).to redirect_to(discipline_lesson_plans_path)
    expect_tracked(
      'plano_de_aula_salvo',
      acao: 'criado', tipo: 'disciplina', turma_id: classroom.id, disciplina_id: discipline.id
    )
  end

  it 'does not track a lesson plan that was not created' do
    create_plan(false)

    expect(response).to render_template(:new)
    expect_not_tracked('plano_de_aula_salvo')
  end
end

RSpec.describe KnowledgeAreaLessonPlansController, type: :controller do
  include_context 'with a tracked teacher and controller errors raised'

  it_behaves_like 'a copy tracked by product analytics',
                  KnowledgeAreaLessonPlanClonerForm, 'knowledge_area_lesson_plan',
                  'plano_de_aula_salvo', 'area_conhecimento'

  let(:knowledge_area_lesson_plan) do
    create(:knowledge_area_lesson_plan, :with_teacher_discipline_classroom, teacher: current_teacher)
  end

  before { allow_any_instance_of(KnowledgeAreaLessonPlan).to receive(:save).and_return(true) }

  it 'tracks the created lesson plan' do
    post :create, params: {
      locale: 'pt-BR',
      knowledge_area_lesson_plan: {
        knowledge_area_ids: discipline.knowledge_area_id.to_s,
        lesson_plan_attributes: { classroom_id: classroom.id, start_at: Date.current, end_at: Date.current + 7.days }
      }
    }

    expect(response).to redirect_to(knowledge_area_lesson_plans_path)
    expect_tracked('plano_de_aula_salvo', acao: 'criado', tipo: 'area_conhecimento', turma_id: classroom.id)
  end

  it 'tracks the updated lesson plan' do
    put :update, params: {
      locale: 'pt-BR', id: knowledge_area_lesson_plan.id,
      knowledge_area_lesson_plan: {
        knowledge_area_ids: knowledge_area_lesson_plan.knowledge_area_ids,
        lesson_plan_attributes: { id: knowledge_area_lesson_plan.lesson_plan_id }
      }
    }

    expect(response).to redirect_to(knowledge_area_lesson_plans_path)
    expect_tracked(
      'plano_de_aula_salvo',
      acao: 'atualizado', tipo: 'area_conhecimento', turma_id: knowledge_area_lesson_plan.lesson_plan.classroom_id
    )
  end
end

RSpec.describe AvaliationsController, type: :controller do
  include_context 'with a tracked teacher and controller errors raised'

  let(:grade_ids) { classroom.grade_ids.join(',') }

  def create_avaliation(saved)
    allow_any_instance_of(Avaliation).to receive(:save).and_return(saved)
    post :create, params: {
      locale: 'pt-BR',
      avaliation: {
        classroom_id: classroom.id, discipline_id: discipline.id, test_date: I18n.l(Date.current),
        description: 'Prova', grade_ids: grade_ids
      }
    }
  end

  def create_for_multiple_classrooms(saved)
    allow_any_instance_of(AvaliationMultipleCreatorForm).to receive(:save).and_return(saved)
    post :create_multiple_classrooms, params: {
      locale: 'pt-BR',
      avaliation_multiple_creator_form: {
        unity_id: unity.id, discipline_id: discipline.id, school_calendar_id: school_calendar.id,
        avaliations_attributes: {
          '0' => { include: '1', classroom_id: classroom.id, test_date: I18n.l(Date.current), grade_ids: grade_ids }
        }
      }
    }
  end

  it 'tracks the created avaliation' do
    create_avaliation(true)

    expect(response).to redirect_to(avaliations_path)
    expect_tracked(
      'avaliacao_cadastrada',
      acao: 'criado', turma_id: classroom.id, disciplina_id: discipline.id, multiplas_turmas: false
    )
  end

  it 'does not track an avaliation that was not created' do
    create_avaliation(false)

    expect(response).to render_template(:new)
    expect_not_tracked('avaliacao_cadastrada')
  end

  it 'tracks the avaliations created for multiple classrooms' do
    create_for_multiple_classrooms(true)

    expect(response).to redirect_to(avaliations_path)
    expect_tracked('avaliacao_cadastrada', acao: 'criado', disciplina_id: discipline.id, multiplas_turmas: true)
  end

  it 'does not track avaliations for multiple classrooms that were not created' do
    create_for_multiple_classrooms(false)

    expect(response).to render_template(:multiple_classrooms)
    expect_not_tracked('avaliacao_cadastrada')
  end
end

RSpec.describe SchoolTermRecoveryDiaryRecordsController, type: :controller do
  include_context 'with a recovery of the tracked teacher'

  it 'tracks the created school term recovery' do
    allow_any_instance_of(SchoolTermRecoveryDiaryRecord).to receive(:save).and_return(true)

    post :create, params: {
      locale: 'pt-BR',
      school_term_recovery_diary_record: {
        step_id: step.id, recorded_at: I18n.l(Date.current),
        recovery_diary_record_attributes: recovery_diary_record_attributes
      }
    }

    expect(response).to redirect_to(school_term_recovery_diary_records_path)
    expect_tracked(
      'recuperacao_lancada',
      tipo: 'etapa', acao: 'criado', turma_id: classroom.id, disciplina_id: discipline.id
    )
  end
end

RSpec.describe FinalRecoveryDiaryRecordsController, type: :controller do
  include_context 'with a recovery of the tracked teacher'

  let(:final_recovery_diary_record) { create(:final_recovery_diary_record) }

  before { allow_any_instance_of(FinalRecoveryDiaryRecord).to receive(:save).and_return(true) }

  it 'tracks the created final recovery' do
    post :create, params: {
      locale: 'pt-BR',
      final_recovery_diary_record: {
        school_calendar_id: school_calendar.id, recovery_diary_record_attributes: recovery_diary_record_attributes
      }
    }

    expect(response).to redirect_to(final_recovery_diary_records_path)
    expect_tracked(
      'recuperacao_lancada',
      tipo: 'final', acao: 'criado', turma_id: classroom.id, disciplina_id: discipline.id
    )
  end

  it 'tracks the updated final recovery' do
    # A lista de alunos em recuperação final vem de uma API externa, consultada antes do save.
    allow(controller).to receive(:fetch_final_recoveries_by_classroom)

    put :update, params: {
      locale: 'pt-BR', id: final_recovery_diary_record.id,
      final_recovery_diary_record: {
        recovery_diary_record_attributes: { id: final_recovery_diary_record.recovery_diary_record_id }
      }
    }

    expect(response).to redirect_to(final_recovery_diary_records_path)
    expect_tracked(
      'recuperacao_lancada',
      tipo: 'final', acao: 'atualizado',
      turma_id: final_recovery_diary_record.classroom_id, disciplina_id: final_recovery_diary_record.discipline_id
    )
  end
end

RSpec.describe AvaliationRecoveryDiaryRecordsController, type: :controller do
  include_context 'with a recovery of the tracked teacher'

  let(:avaliation_recovery_diary_record) do
    avaliation = create(:avaliation, :with_teacher_discipline_classroom, teacher: current_teacher)
    recovery_diary_record = create(
      :recovery_diary_record, :with_students,
      classroom: avaliation.classroom, discipline: avaliation.discipline,
      teacher: current_teacher, teacher_id: current_teacher.id
    )
    recovery_diary_record.not_validate_columns = true

    create(:avaliation_recovery_diary_record, avaliation: avaliation, recovery_diary_record: recovery_diary_record)
  end
  let(:recovery_student) { avaliation_recovery_diary_record.recovery_diary_record.students.first }

  before { allow_any_instance_of(AvaliationRecoveryDiaryRecord).to receive(:save).and_return(true) }

  it 'tracks the created avaliation recovery' do
    post :create, params: {
      locale: 'pt-BR',
      avaliation_recovery_diary_record: { recovery_diary_record_attributes: recovery_diary_record_attributes }
    }

    expect(response).to redirect_to(avaliation_recovery_diary_records_path)
    expect_tracked(
      'recuperacao_lancada',
      tipo: 'avaliacao', acao: 'criado', turma_id: classroom.id, disciplina_id: discipline.id
    )
  end

  it 'tracks the updated avaliation recovery' do
    put :update, params: {
      locale: 'pt-BR', id: avaliation_recovery_diary_record.id,
      avaliation_recovery_diary_record: {
        recovery_diary_record_attributes: {
          id: avaliation_recovery_diary_record.recovery_diary_record_id,
          students_attributes: {
            '0' => { id: recovery_student.id, student_id: recovery_student.student_id, score: '8' }
          }
        }
      }
    }

    expect(response).to redirect_to(avaliation_recovery_diary_records_path)
    expect_tracked(
      'recuperacao_lancada',
      tipo: 'avaliacao', acao: 'atualizado',
      turma_id: avaliation_recovery_diary_record.classroom_id,
      disciplina_id: avaliation_recovery_diary_record.discipline_id
    )
  end
end

RSpec.describe AvaliationRecoveryLowestNotesController, type: :controller do
  include_context 'with a recovery of the tracked teacher'

  let(:lowest_note_recovery) { create(:avaliation_recovery_lowest_note) }

  before { allow_any_instance_of(AvaliationRecoveryLowestNote).to receive(:save).and_return(true) }

  it 'tracks the created lowest note recovery' do
    post :create, params: {
      locale: 'pt-BR',
      avaliation_recovery_lowest_note: {
        step_id: step.id, recorded_at: I18n.l(Date.current),
        recovery_diary_record_attributes: recovery_diary_record_attributes
      }
    }

    expect(response).to redirect_to(avaliation_recovery_lowest_notes_path)
    expect_tracked(
      'recuperacao_lancada',
      tipo: 'menor_nota', acao: 'criado', turma_id: classroom.id, disciplina_id: discipline.id
    )
  end

  it 'tracks the updated lowest note recovery' do
    put :update, params: {
      locale: 'pt-BR', id: lowest_note_recovery.id,
      avaliation_recovery_lowest_note: {
        recovery_diary_record_attributes: { id: lowest_note_recovery.recovery_diary_record_id }
      }
    }

    expect(response).to redirect_to(avaliation_recovery_lowest_notes_path)
    expect_tracked(
      'recuperacao_lancada',
      tipo: 'menor_nota', acao: 'atualizado',
      turma_id: lowest_note_recovery.classroom_id, disciplina_id: lowest_note_recovery.discipline_id
    )
  end
end

RSpec.describe KnowledgeAreaTeachingPlansController, type: :controller do
  include_context 'with a tracked teacher and controller errors raised'

  let(:knowledge_area_id) { discipline.knowledge_area_id }
  let(:knowledge_area_teaching_plan) do
    teaching_plan = create(:teaching_plan, :with_teacher_discipline_classroom, objectives: [])

    create(
      :knowledge_area_teaching_plan,
      teaching_plan: teaching_plan, knowledge_area_ids: knowledge_area_id, teacher_id: current_teacher.id
    )
  end

  def copy_plan(valid)
    allow(user).to receive(:can_change?).and_return(true)
    allow(controller).to receive(:current_user).and_return(user)
    allow_any_instance_of(CopyKnowledgeAreaTeachingPlanForm).to receive(:valid?).and_return(valid)
    allow(CopyKnowledgeAreaTeachingPlanWorker).to receive(:perform_in)

    post :do_copy, params: {
      locale: 'pt-BR', id: knowledge_area_teaching_plan.id,
      copy_knowledge_area_teaching_plan_form: {
        id: knowledge_area_teaching_plan.id, year: '2018', unities_ids: unity.id.to_s, grades_ids: ''
      }
    }
  end

  it 'tracks the created teaching plan with its year' do
    allow_any_instance_of(KnowledgeAreaTeachingPlan).to receive(:save).and_return(true)

    post :create, params: {
      locale: 'pt-BR',
      knowledge_area_teaching_plan: {
        knowledge_area_ids: knowledge_area_id.to_s,
        teaching_plan_attributes: {
          year: school_calendar.year, unity_id: unity.id, grade_id: classroom.grade_ids.first
        }
      }
    }

    expect(response).to redirect_to(knowledge_area_teaching_plans_path)
    expect_tracked(
      'plano_de_ensino_salvo', acao: 'criado', tipo: 'area_conhecimento', ano: school_calendar.year
    )
  end

  it 'tracks the updated teaching plan with its year' do
    allow_any_instance_of(KnowledgeAreaTeachingPlan).to receive(:save).and_return(true)

    put :update, params: {
      locale: 'pt-BR', id: knowledge_area_teaching_plan.id,
      knowledge_area_teaching_plan: {
        knowledge_area_ids: knowledge_area_id.to_s,
        teaching_plan_attributes: { id: knowledge_area_teaching_plan.teaching_plan_id }
      }
    }

    expect(response).to redirect_to(knowledge_area_teaching_plans_path)
    expect_tracked(
      'plano_de_ensino_salvo',
      acao: 'atualizado', tipo: 'area_conhecimento', ano: knowledge_area_teaching_plan.teaching_plan.year
    )
  end

  it 'tracks the copy request with the target year' do
    copy_plan(true)

    expect(response).to redirect_to(knowledge_area_teaching_plans_path)
    expect(CopyKnowledgeAreaTeachingPlanWorker).to have_received(:perform_in)
    expect_tracked('plano_de_ensino_salvo', acao: 'copiado', tipo: 'area_conhecimento', ano: 2018)
  end

  it 'does not track a copy request refused by the form' do
    copy_plan(false)

    expect(response).to render_template(:copy)
    expect(CopyKnowledgeAreaTeachingPlanWorker).not_to have_received(:perform_in)
    expect_not_tracked('plano_de_ensino_salvo')
  end
end

RSpec.describe DisciplineTeachingPlansController, type: :controller do
  include_context 'with a tracked teacher and controller errors raised'

  it 'tracks the created teaching plan with its year' do
    allow_any_instance_of(DisciplineTeachingPlan).to receive(:save).and_return(true)

    post :create, params: {
      locale: 'pt-BR',
      discipline_teaching_plan: {
        discipline_id: discipline.id,
        teaching_plan_attributes: {
          year: school_calendar.year, unity_id: unity.id, grade_id: classroom.grade_ids.first
        }
      }
    }

    expect(response).to redirect_to(discipline_teaching_plans_path)
    expect_tracked('plano_de_ensino_salvo', acao: 'criado', tipo: 'disciplina', ano: school_calendar.year)
  end
end

RSpec.describe LessonsBoardsController, type: :controller do
  include_context 'with a tracked teacher and controller errors raised'

  def create_board(saved)
    allow_any_instance_of(LessonsBoard).to receive(:save).and_return(saved)
    allow_any_instance_of(LessonsBoard).to receive(:duplicated?).and_return(false)
    post :create, params: {
      locale: 'pt-BR',
      lessons_board: { classrooms_grade_id: classroom.classrooms_grades.first.id, period: Periods::MATUTINAL }
    }
  end

  it 'tracks the created lessons board' do
    create_board(true)

    expect(response).to redirect_to(lessons_boards_path)
    expect_tracked('quadro_de_aulas_salvo', acao: 'criado', turma_id: classroom.id, periodo: Periods::MATUTINAL.to_i)
  end

  it 'does not track a lessons board that was not created' do
    create_board(false)

    expect(response).to render_template(:new)
    expect_not_tracked('quadro_de_aulas_salvo')
  end
end

RSpec.describe ObservationDiaryRecordsController, type: :controller do
  include_context 'with a tracked teacher and controller errors raised'

  def create_record(saved)
    allow_any_instance_of(ObservationDiaryRecord).to receive(:save).and_return(saved)
    post :create, params: {
      locale: 'pt-BR',
      observation_diary_record: {
        school_calendar_id: school_calendar.id, unity_id: unity.id, classroom_id: classroom.id,
        discipline_id: discipline.id, date: Date.current
      }
    }
  end

  it 'tracks the created observation diary' do
    create_record(true)

    expect(response).to redirect_to(observation_diary_records_path)
    expect_tracked(
      'diario_de_observacao_salvo', acao: 'criado', turma_id: classroom.id, disciplina_id: discipline.id
    )
  end

  it 'does not track an observation diary that was not created' do
    create_record(false)

    expect(response).to render_template(:new)
    expect_not_tracked('diario_de_observacao_salvo')
  end
end
