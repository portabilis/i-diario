require 'rails_helper'

RSpec.describe ConceptualExamsInBatchsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  let(:user_role) { user.user_roles.first }
  let(:unity) { user_role.unity }
  let(:school_calendar) { create(:school_calendar, unity: unity) }
  let(:classroom) do
    create(
      :classroom,
      :score_type_concept_create_rule,
      :with_classroom_semester_steps,
      unity: unity,
      school_calendar: school_calendar
    )
  end
  let(:teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:other_discipline) { create(:discipline) }

  let!(:teacher_discipline_classrooms) do
    [discipline, other_discipline].map do |teacher_discipline|
      create(
        :teacher_discipline_classroom,
        teacher: teacher,
        classroom: classroom,
        discipline: teacher_discipline,
        score_type: ScoreTypes::CONCEPT
      )
    end
  end

  let!(:exam_both_disciplines) do
    create(
      :conceptual_exam,
      :with_student_enrollment_classroom,
      :with_one_value,
      classroom: classroom,
      teacher_id: teacher.id,
      student: create(:student),
      discipline: discipline
    ).tap do |exam|
      create(:conceptual_exam_value, conceptual_exam: exam, discipline: other_discipline)
    end
  end

  let(:params) do
    {
      locale: 'pt-BR',
      conceptual_exam: {
        classroom_id: classroom.id,
        step_number: exam_both_disciplines.step_number,
        discipline_id: discipline.id
      }
    }
  end

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_user_classroom).and_return(classroom)
    allow(controller).to receive(:current_user_discipline).and_return(discipline)
    allow(controller).to receive(:current_teacher).and_return(teacher)
    allow(controller).to receive(:current_teacher_id).and_return(teacher.id)
    allow(controller).to receive(:current_teacher_period).and_return(Periods::FULL.to_i)
    allow(controller).to receive(:current_unity).and_return(unity)
    allow(controller).to receive(:adjusted_period)
    allow(controller).to receive(:require_allow_to_modify_prev_years)
    allow(controller).to receive(:require_specific_teacher)
    allow(controller).to receive(:conceptual_exams_status).and_return({})
    request.env['REQUEST_PATH'] = ''
  end

  describe 'GET #index' do
    context 'when the filter is a scalar value' do
      it 'renders the list without filter' do
        get :index, params: { locale: 'pt-BR', filter: 'abc' }

        expect(response).to have_http_status(:ok)
        expect(assigns(:conceptual_exams)).to be_a(ActiveRecord::Relation)
      end
    end
  end

  describe 'DELETE #destroy_multiple' do
    context 'when the step has concepts of the discipline' do
      it 'destroys them and reports success' do
        delete :destroy_multiple, params: params

        expect(flash[:success]).to eq(I18n.t('conceptual_exams_in_batchs.messages.destroy_success'))
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).pluck(:discipline_id)
        ).to eq([other_discipline.id])
      end
    end

    # A etapa continua na listagem pelos conceitos de outra disciplina, então o botão
    # Excluir segue disponível depois que a disciplina do professor já foi excluída
    context 'when the concepts of the discipline were already destroyed' do
      before do
        ConceptualExamsInBatchs::DestroyMultiple.new(ActionController::Parameters.new(params)).call!
      end

      it 'warns that there was nothing to destroy instead of reporting success' do
        delete :destroy_multiple, params: params

        expect(flash[:success]).to be_nil
        expect(flash[:warning]).to eq(I18n.t('conceptual_exams_in_batchs.messages.destroy_nothing'))
        expect(response).to redirect_to(conceptual_exams_in_batchs_path)
      end

      it 'keeps the concepts of the other discipline' do
        delete :destroy_multiple, params: params

        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).pluck(:discipline_id)
        ).to eq([other_discipline.id])
      end
    end
  end

  describe '#current_teacher_discipline_classroom' do
    let(:memory_store) { ActiveSupport::Cache::MemoryStore.new }
    let(:other_entity) { build(:entity, id: entity.id + 1) }

    before do
      allow(Rails).to receive(:cache).and_return(memory_store)
    end

    it 'does not reuse the link cached by another entity for the same classroom and teacher ids' do
      allow(controller).to receive(:current_entity).and_return(other_entity)
      controller.send(:current_teacher_discipline_classroom)

      teacher_discipline_classrooms.each { |link| link.update!(allow_absence_by_discipline: 0) }
      allow(controller).to receive(:current_entity).and_return(entity)

      expect(controller.send(:current_teacher_discipline_classroom).allow_absence_by_discipline).to eq(0)
    end
  end
end
