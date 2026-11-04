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

    context 'when checking the teacher link with the classroom' do
      let(:current_teacher) { create(:teacher) }

      before do
        allow(controller).to receive(:current_teacher).and_return(current_teacher)
        allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
        allow(controller).to receive(:require_specific_teacher).and_call_original
      end

      it 'redirects with an alert when the teacher has no link with the classroom' do
        get :index, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_specific_teacher'))
      end

      it 'redirects with an alert when the link does not allow absence by discipline' do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          teacher: current_teacher,
          discipline: discipline,
          allow_absence_by_discipline: 0
        )

        get :index, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_specific_teacher'))
      end

      it 'redirects with an alert when the link has no absence by discipline value' do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          teacher: current_teacher,
          discipline: discipline,
          allow_absence_by_discipline: nil
        )

        get :index, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_specific_teacher'))
      end

      it 'renders the list when the link allows absence by discipline' do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          teacher: current_teacher,
          discipline: discipline,
          allow_absence_by_discipline: 1
        )

        get :index, params: { locale: 'pt-BR' }

        expect(response).to have_http_status(:ok)
        expect(flash[:alert]).to be_nil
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

  # A turma e a disciplina chegam no pedido: sem o alcance por turma e sem a conferência da
  # disciplina do perfil, o lote grava e apaga em turma alheia e em disciplina que a tela não
  # oferece. O rescue_from Exception da ApplicationController também redireciona para a raiz, e
  # sem flash[:error]: os exemplos de negação conferem o flash para não passar quando a action
  # estoura em vez de negar
  describe 'classroom reach and discipline of the profile' do
    def sign_in_as(other_user, teacher: nil)
      sign_out(user)
      sign_in(other_user)
      allow(controller).to receive(:current_teacher).and_return(teacher)
      allow(controller).to receive(:current_teacher_id).and_return(teacher&.id)
    end

    def expect_denied(message = I18n.t('pundit.default'))
      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(message)
    end

    def value_of(discipline_id)
      exam_both_disciplines.conceptual_exam_values.find_by(discipline_id: discipline_id)
    end

    def create_params
      {
        locale: 'pt-BR',
        conceptual_exam: {
          classroom_id: classroom.id,
          step_id: exam_both_disciplines.step_id,
          recorded_at: exam_both_disciplines.recorded_at,
          discipline_id: discipline.id
        }
      }
    end

    def multiple_values_params(value_discipline_id, value)
      {
        locale: 'pt-BR',
        conceptual_exam: {
          classroom_id: classroom.id,
          step_id: exam_both_disciplines.step_id,
          recorded_at: exam_both_disciplines.recorded_at,
          conceptual_exam_values_attributes: {
            '0' => {
              student_id: exam_both_disciplines.student_id,
              discipline_id: value_discipline_id,
              value: value
            }
          }
        }
      }
    end

    context 'when the current teacher has no link to the classroom' do
      let(:unlinked_teacher) { create(:teacher) }

      before do
        sign_in_as(
          create(:user, :with_user_role_teacher, admin: false, teacher: unlinked_teacher),
          teacher: unlinked_teacher
        )
      end

      it 'denies the exclusion and keeps the concepts of both disciplines' do
        delete :destroy_multiple, params: params

        expect_denied(I18n.t('pundit.classroom_reach.teacher_without_link'))
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).count
        ).to eq(2)
      end

      it 'denies the write and keeps the concept of the discipline' do
        original_value = value_of(discipline.id).value

        put :create_or_update_multiple, params: multiple_values_params(discipline.id, original_value.to_i + 1)

        expect_denied(I18n.t('pundit.classroom_reach.teacher_without_link'))
        expect(value_of(discipline.id).reload.value).to eq(original_value)
      end

      it 'denies the launch of the whole classroom' do
        post :create, params: create_params

        expect_denied(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end

      it 'denies the exclusion when the classroom comes in a list with a classroom of the teacher' do
        own_classroom = create(:classroom, unity: unity, school_calendar: school_calendar)
        create(
          :teacher_discipline_classroom,
          teacher: unlinked_teacher,
          classroom: own_classroom,
          discipline: discipline
        )

        delete :destroy_multiple, params: params.deep_merge(
          conceptual_exam: { classroom_id: [own_classroom.id, classroom.id] }
        )

        expect_denied(I18n.t('pundit.classroom_reach.teacher_without_link'))
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).count
        ).to eq(2)
      end
    end

    context 'when the current teacher is linked but sends the discipline of another profile' do
      before do
        sign_in_as(create(:user, :with_user_role_teacher, admin: false, teacher: teacher), teacher: teacher)
      end

      it 'denies the exclusion and keeps the concept of the other discipline' do
        delete :destroy_multiple, params: params.deep_merge(conceptual_exam: { discipline_id: other_discipline.id })

        expect_denied
        expect(value_of(other_discipline.id)).to be_present
      end

      it 'denies the write and keeps the concept of the other discipline' do
        original_value = value_of(other_discipline.id).value

        put :create_or_update_multiple, params: multiple_values_params(other_discipline.id, original_value.to_i + 1)

        expect_denied
        expect(value_of(other_discipline.id).reload.value).to eq(original_value)
      end
    end

    context 'when the current teacher is linked and sends the discipline of the profile' do
      before do
        sign_in_as(create(:user, :with_user_role_teacher, admin: false, teacher: teacher), teacher: teacher)
      end

      it 'destroys the concepts of the discipline and keeps the concept of the other' do
        delete :destroy_multiple, params: params

        expect(flash[:success]).to eq(I18n.t('conceptual_exams_in_batchs.messages.destroy_success'))
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).pluck(:discipline_id)
        ).to eq([other_discipline.id])
      end

      it 'saves the values of the discipline of the profile' do
        original_value = value_of(discipline.id).value

        put :create_or_update_multiple, params: multiple_values_params(discipline.id, original_value.to_i + 1)

        expect(flash[:success]).to eq(I18n.t('conceptual_exams_in_batchs.messages.create_success'))
        expect(value_of(discipline.id).reload.value).to eq(original_value + 1)
      end
    end

    # A policy da tela é conferida de verdade aqui: alcançar a turma não basta sem a permissão
    context 'when the role has no permission on conceptual exams' do
      before do
        allow(controller).to receive(:authorize).and_call_original
        sign_in_as(create(:user, :with_user_role_teacher, admin: false, teacher: teacher), teacher: teacher)
      end

      it 'denies the exclusion and keeps both concepts' do
        delete :destroy_multiple, params: params

        expect_denied
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).count
        ).to eq(2)
      end
    end
  end
end
