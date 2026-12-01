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

  # O layout referencia os pacotes do webpack, que o CI não compila antes dos specs.
  before do
    allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
    allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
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

  describe 'POST #create' do
    render_views

    let(:create_params) do
      {
        locale: 'pt-BR',
        conceptual_exam: {
          unity_id: unity.id,
          classroom_id: classroom_id,
          recorded_at: recorded_at,
          step_id: step_id
        }
      }
    end
    let(:classroom_id) { classroom.id }
    let(:recorded_at) { Date.current.to_s }
    let(:classroom_step_id) { StepsFetcher.new(classroom).steps.first.id }

    context 'when the step does not belong to the classroom calendar' do
      let(:step_id) { create(:school_calendar_step).id }

      it 'returns to the form with the entered classroom and an error message' do
        post :create, params: create_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('conceptual_exams_in_batchs.messages.step_not_found'))
        expect(response.body).to include(I18n.t('conceptual_exams_in_batchs.messages.step_not_found'))
        expect(assigns(:conceptual_exam).classroom_id).to eq(classroom.id)
      end
    end

    context 'when the step is blank' do
      let(:step_id) { '' }

      it 'returns to the form with an error message' do
        post :create, params: create_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('conceptual_exams_in_batchs.messages.step_not_found'))
      end
    end

    context 'when the classroom has no school calendar for the year' do
      let(:classroom_without_school_calendar) { create(:classroom) }
      let(:classroom_id) { classroom_without_school_calendar.id }
      let(:step_id) { '' }

      it 'returns to the form with an error message' do
        expect(StepsFetcher.new(classroom_without_school_calendar).school_calendar).to be_nil

        post :create, params: create_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('conceptual_exams_in_batchs.messages.step_not_found'))
      end
    end

    context 'when the classroom is blank' do
      let(:classroom_id) { '' }
      let(:step_id) { '' }

      it 'returns to the form with an error message instead of the generic error' do
        post :create, params: create_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('conceptual_exams_in_batchs.messages.classroom_not_found'))
      end
    end

    context 'when the recorded date is blank' do
      let(:recorded_at) { '' }
      let(:step_id) { classroom_step_id }

      it 'returns to the form with the entered classroom, step and the date message' do
        post :create, params: create_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('errors.messages.not_school_term_day'))
        expect(assigns(:conceptual_exam).classroom_id).to eq(classroom.id)
        expect(assigns(:conceptual_exam).step_id.to_i).to eq(classroom_step_id)
      end
    end

    context 'when the recorded date does not exist' do
      let(:recorded_at) { '31/02/2026' }
      let(:step_id) { classroom_step_id }

      it 'returns to the form with the date message instead of the generic error' do
        post :create, params: create_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('errors.messages.not_school_term_day'))
      end
    end

    context 'when the recorded date is not a school day of the step' do
      let(:recorded_at) { (Date.current + 10.years).to_s }
      let(:step_id) { classroom_step_id }

      it 'returns to the form with the entered classroom and the date message' do
        post :create, params: create_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('errors.messages.not_school_term_day'))
        expect(assigns(:conceptual_exam).classroom_id).to eq(classroom.id)
      end
    end
  end

  describe 'PUT #create_or_update_multiple' do
    render_views

    let(:update_params) do
      {
        locale: 'pt-BR',
        conceptual_exam: {
          unity_id: unity.id,
          classroom_id: classroom.id,
          recorded_at: Date.current.to_s,
          step_id: step_id,
          conceptual_exam_values_attributes: {}
        }
      }
    end

    context 'when the step belongs to the classroom calendar' do
      let(:step) { StepsFetcher.new(classroom).steps.first }
      let(:step_id) { step.id }

      before { allow(ProductAnalytics).to receive(:track) }

      def save_batch(saved)
        creator = instance_double(ConceptualExamsInBatchs::CreateOrUpdateMultiple, call!: saved)
        allow(ConceptualExamsInBatchs::CreateOrUpdateMultiple).to receive(:new).and_return(creator)

        put :create_or_update_multiple, params: update_params
      end

      it 'tracks the saved batch of concepts' do
        save_batch(true)

        expect(ProductAnalytics).to have_received(:track).with(
          'notas_lancadas', tipo: 'conceitual_em_lote', turma_id: classroom.id, etapa: step.step_number
        )
      end

      it 'does not track a batch that was not saved' do
        save_batch(false)

        expect(ProductAnalytics).not_to have_received(:track).with('notas_lancadas', any_args)
      end
    end

    context 'when the step does not belong to the classroom calendar' do
      let(:step_id) { create(:school_calendar_step).id }

      it 'returns to the form with an error message without building the exams' do
        expect(ConceptualExamsInBatchs::CreateOrUpdateMultiple).not_to receive(:new)

        put :create_or_update_multiple, params: update_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('conceptual_exams_in_batchs.messages.step_not_found'))
      end
    end

    context 'when the step is blank' do
      let(:step_id) { '' }

      it 'returns to the form with an error message without building the exams' do
        expect(ConceptualExamsInBatchs::CreateOrUpdateMultiple).not_to receive(:new)

        put :create_or_update_multiple, params: update_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('conceptual_exams_in_batchs.messages.step_not_found'))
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

  # O lote grava só a disciplina do perfil: o seletor não pode oferecer a turma em que o
  # professor linkado a ela não leciona essa disciplina
  describe '#classrooms_by_current_profile' do
    let(:third_discipline) { create(:discipline) }
    let(:other_teacher) { create(:teacher) }
    let(:same_discipline_classroom) { create(:classroom, unity: unity, year: classroom.year) }
    let(:shared_classroom) { create(:classroom, unity: unity, year: classroom.year) }

    before do
      allow(controller).to receive(:current_school_year).and_return(classroom.year)

      create(
        :teacher_discipline_classroom,
        teacher: teacher,
        classroom: same_discipline_classroom,
        discipline: discipline
      )
      create(
        :teacher_discipline_classroom,
        teacher: teacher,
        classroom: shared_classroom,
        discipline: third_discipline
      )
      create(
        :teacher_discipline_classroom,
        teacher: other_teacher,
        classroom: shared_classroom,
        discipline: discipline
      )
    end

    it 'lists only the classrooms where the teacher teaches the discipline of the profile' do
      expect(controller.send(:classrooms_by_current_profile)).to contain_exactly(classroom, same_discipline_classroom)
    end
  end

  describe '#student_enrollments' do
    let(:memory_store) { ActiveSupport::Cache::MemoryStore.new }
    let(:step) { StepsFetcher.new(classroom).steps.first }

    before do
      allow(Rails).to receive(:cache).and_return(memory_store)
      allow(StudentEnrollmentsList).to receive(:new) do |args|
        double(student_enrollments: [args[:classroom].id, args[:discipline].id])
      end
    end

    def enrollments_of(target_classroom)
      controller.send(:student_enrollments, step.start_at, step.end_at, target_classroom)
    end

    it 'does not reuse the enrollments cached for another classroom with the same description' do
      homonym_classroom = create(:classroom, description: classroom.description)

      enrollments_of(homonym_classroom)

      expect(enrollments_of(classroom)).to eq([classroom.id, discipline.id])
    end

    it 'does not reuse the enrollments cached for another discipline of the same classroom' do
      allow(controller).to receive(:current_user_discipline).and_return(other_discipline)
      enrollments_of(classroom)

      allow(controller).to receive(:current_user_discipline).and_return(discipline)

      expect(enrollments_of(classroom)).to eq([classroom.id, discipline.id])
    end

    it 'does not reuse the enrollments cached for another period of the same classroom and discipline' do
      allow(StudentEnrollmentsList).to receive(:new) do |args|
        double(student_enrollments: [args[:classroom].id, args[:period]])
      end
      allow(controller).to receive(:adjusted_period).and_call_original

      allow(controller).to receive(:current_teacher_period).and_return(Periods::FULL.to_i)
      controller.send(:adjusted_period)
      enrollments_of(classroom)

      allow(controller).to receive(:current_teacher_period).and_return(Periods::MATUTINAL.to_i)
      controller.send(:adjusted_period)

      expect(enrollments_of(classroom)).to eq([classroom.id, Periods::MATUTINAL.to_i])
    end

    it 'does not reuse the enrollments cached by another entity for the same classroom id' do
      allow(controller).to receive(:current_entity).and_return(build(:entity, id: entity.id + 1))
      enrollments_of(classroom)

      allow(StudentEnrollmentsList).to receive(:new).and_return(double(student_enrollments: [:own_entity]))
      allow(controller).to receive(:current_entity).and_return(entity)

      expect(enrollments_of(classroom)).to eq([:own_entity])
    end
  end

  describe '#conceptual_exams_status' do
    let(:memory_store) { ActiveSupport::Cache::MemoryStore.new }

    before do
      allow(Rails).to receive(:cache).and_return(memory_store)
      allow(controller).to receive(:conceptual_exams_status).and_call_original
    end

    it 'does not reuse the status cached by another entity for the same classroom and teacher ids' do
      current_exams = ConceptualExam.where(id: exam_both_disciplines.id)

      Entity.current = build(:entity, id: entity.id + 1)
      other_entity_status = controller.send(:conceptual_exams_status, current_exams)
      Entity.current = entity

      expect(other_entity_status).not_to be_empty
      expect(controller.send(:conceptual_exams_status, ConceptualExam.none)).to eq({})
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

      it 'clears only the status cached for the entity of the request' do
        memory_store = ActiveSupport::Cache::MemoryStore.new
        allow(Rails).to receive(:cache).and_return(memory_store)

        base_service = ConceptualExamsInBatchs::Base.new
        steps_size = StepsFetcher.new(classroom).steps.size

        Entity.current = build(:entity, id: entity.id + 1)
        other_entity_key = base_service.status_cache_key(classroom, teacher.id, steps_size)
        Entity.current = entity
        own_entity_key = base_service.status_cache_key(classroom, teacher.id, steps_size)

        memory_store.write(other_entity_key, {})
        memory_store.write(own_entity_key, {})

        original_value = value_of(discipline.id).value
        put :create_or_update_multiple, params: multiple_values_params(discipline.id, original_value.to_i + 1)

        expect(memory_store.exist?(own_entity_key)).to be(false)
        expect(memory_store.exist?(other_entity_key)).to be(true)
      end
    end

    # Alcançar a turma não basta: o vínculo do professor com ela precisa ser na disciplina que
    # o lote grava, senão o conceito sobrescreve o de outro professor
    context 'when the current teacher is linked to the classroom only by another discipline' do
      let(:other_subject_teacher) { create(:teacher) }

      before do
        create(
          :teacher_discipline_classroom,
          teacher: other_subject_teacher,
          classroom: classroom,
          discipline: other_discipline,
          score_type: ScoreTypes::CONCEPT
        )
        sign_in_as(
          create(:user, :with_user_role_teacher, admin: false, teacher: other_subject_teacher),
          teacher: other_subject_teacher
        )
      end

      it 'denies the exclusion and keeps the concepts of both disciplines' do
        delete :destroy_multiple, params: params

        expect_denied
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).count
        ).to eq(2)
      end

      it 'denies the write and keeps the concept of the discipline' do
        original_value = value_of(discipline.id).value

        put :create_or_update_multiple, params: multiple_values_params(discipline.id, original_value.to_i + 1)

        expect_denied
        expect(value_of(discipline.id).reload.value).to eq(original_value)
      end

      it 'denies the launch of the whole classroom' do
        post :create, params: create_params

        expect_denied
      end
    end

    # A recusa vale apenas para o papel de professor: administrador e servidor seguem somente
    # pelo ClassroomReach, o caminho de quem responde pelo professor assumido
    context 'when the user is an administrator and the assumed teacher has no link by the discipline' do
      let(:unlinked_teacher) { create(:teacher) }

      before do
        allow(controller).to receive(:current_teacher).and_return(unlinked_teacher)
        allow(controller).to receive(:current_teacher_id).and_return(unlinked_teacher.id)
      end

      it 'destroys the concepts of the discipline of the profile' do
        delete :destroy_multiple, params: params

        expect(flash[:success]).to eq(I18n.t('conceptual_exams_in_batchs.messages.destroy_success'))
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).pluck(:discipline_id)
        ).to eq([other_discipline.id])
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

  # O papel do administrador da factory não tem permissão de alterar anos letivos encerrados,
  # então o lançamento depende do período de lançamento das etapas da turma do perfil
  context 'when the role cannot change closed school years' do
    let(:create_params) do
      {
        locale: 'pt-BR',
        conceptual_exam: {
          unity_id: unity.id,
          classroom_id: classroom.id,
          recorded_at: (Date.current + 10.years).to_s,
          step_id: StepsFetcher.new(classroom).steps.first.id
        }
      }
    end

    before do
      allow(controller).to receive(:require_allow_to_modify_prev_years).and_call_original
    end

    it 'uses a role without the permission' do
      expect(user.can_change_school_year?).to be(false)
      expect(user.current_role_is_admin_or_employee?).to be(true)
    end

    context 'when the submitted classroom is not the profile classroom' do
      let(:submitted_classroom) do
        create(
          :classroom,
          :score_type_concept_create_rule,
          :with_classroom_semester_steps,
          unity: unity,
          school_calendar: school_calendar
        )
      end

      it 'uses the steps of the submitted classroom' do
        post :create, params: create_params.deep_merge(
          conceptual_exam: {
            classroom_id: submitted_classroom.id,
            step_id: StepsFetcher.new(submitted_classroom).steps.first.id
          }
        )

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('errors.messages.not_school_term_day'))
      end
    end

    context 'when the posting period is open' do
      it 'proceeds with POST #create' do
        post :create, params: create_params

        expect(response).to render_template(:new)
        expect(flash.now[:error]).to eq(I18n.t('errors.messages.not_school_term_day'))
      end

      it 'proceeds with DELETE #destroy_multiple' do
        delete :destroy_multiple, params: params

        expect(flash[:success]).to eq(I18n.t('conceptual_exams_in_batchs.messages.destroy_success'))
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).pluck(:discipline_id)
        ).to eq([other_discipline.id])
      end
    end

    context 'when the posting period is closed' do
      before do
        StepsFetcher.new(classroom).steps.update_all(
          start_date_for_posting: Date.current - 1.year,
          end_date_for_posting: Date.current - 1.day
        )
      end

      it 'blocks POST #create with the closed year message' do
        post :create, params: create_params

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.not_allowed_to_modify_prev_years'))
      end

      it 'blocks DELETE #destroy_multiple and keeps the concepts' do
        delete :destroy_multiple, params: params

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.not_allowed_to_modify_prev_years'))
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).pluck(:discipline_id)
        ).to match_array([discipline.id, other_discipline.id])
      end
    end
  end
end
