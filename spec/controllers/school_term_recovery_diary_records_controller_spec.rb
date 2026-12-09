require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe SchoolTermRecoveryDiaryRecordsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  let(:step_error_message) do
    I18n.t(
      :not_belongs_to_classroom,
      scope: %i[activerecord errors models school_term_recovery_diary_record attributes step_id]
    )
  end

  let(:current_user) { create(:user) }
  let(:teacher) { create(:teacher) }
  let(:classroom) { create(:classroom, :with_classroom_semester_steps) }
  let(:discipline) { create(:discipline) }
  let(:unity) { classroom.unity }

  # O layout referencia os pacotes do webpack, que não são compilados no ambiente de teste.
  before do
    allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
    allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
    sign_in(current_user)
    allow(controller).to receive(:current_user_classroom).and_return(classroom)
    allow(controller).to receive(:current_user_discipline).and_return(discipline)
    allow(controller).to receive(:current_teacher).and_return(teacher)
    allow(controller).to receive(:current_unity).and_return(unity)
  end

  describe '#edit' do
    let(:current_user) do
      create(:user, :with_user_role_administrator, current_classroom_id: classroom.id)
    end

    let(:recovery_classroom) do
      create(:classroom, :with_classroom_semester_steps, :score_type_numeric_and_concept_create_rule)
    end

    let(:recovery_diary_record) do
      create(
        :recovery_diary_record,
        :with_teacher_discipline_classroom,
        :with_students,
        classroom: recovery_classroom,
        discipline: discipline,
        teacher: teacher
      )
    end

    let(:school_term_recovery_diary_record) do
      create(:school_term_recovery_diary_record, recovery_diary_record: recovery_diary_record)
    end

    before do
      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:require_allow_to_modify_prev_years).and_return(true)
    end

    context 'when the record belongs to a classroom other than the profile one' do
      it 'loads the step from the classroom of the record' do
        get :edit, params: { id: school_term_recovery_diary_record.id, locale: 'pt-BR' }

        expect(response).to have_http_status(:ok)
        expect(assigns(:school_term_recovery_diary_record).step_id).to eq(
          recovery_classroom.calendar.classroom_steps.first.id
        )
      end
    end
  end

  describe '#update' do
    let(:current_user) do
      create(:user, :with_user_role_administrator, current_classroom_id: classroom.id)
    end

    let(:recovery_classroom) do
      create(
        :classroom,
        :with_classroom_semester_steps,
        :score_type_numeric_and_concept_create_rule,
        :with_student_enrollment_classroom
      )
    end

    let(:recovery_diary_record) do
      create(
        :recovery_diary_record,
        :with_teacher_discipline_classroom,
        :with_students,
        classroom: recovery_classroom,
        discipline: discipline,
        teacher: teacher
      )
    end

    let(:school_term_recovery_diary_record) do
      create(:school_term_recovery_diary_record, recovery_diary_record: recovery_diary_record)
    end

    before do
      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:current_teacher_id).and_return(teacher.id)
      allow(controller).to receive(:require_allow_to_modify_prev_years).and_return(true)
    end

    context 'when the step is from another classroom calendar' do
      render_views

      it 'renders the form with the error and the students row' do
        expect(Honeybadger).not_to receive(:notify)

        patch :update, params: {
          id: school_term_recovery_diary_record.id,
          locale: 'pt-BR',
          school_term_recovery_diary_record: {
            step_id: classroom.calendar.classroom_steps.first.id,
            recorded_at: school_term_recovery_diary_record.recorded_at,
            recovery_diary_record_attributes: { id: recovery_diary_record.id }
          }
        }

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit)
        expect(response.body).to include('nested-fields')
        expect(response.body).not_to include(I18n.t('errors.general.error'))
        expect(response.body).to include(step_error_message)
        expect(assigns(:school_term_recovery_diary_record).errors[:step_id]).to include(step_error_message)
      end
    end

    context 'when the step belongs to the classroom of the record' do
      it 'tracks the saved recovery' do
        allow(ProductAnalytics).to receive(:track)
        # O lançamento só grava na turma e na disciplina do perfil
        current_user.update!(current_classroom_id: recovery_classroom.id, current_discipline_id: discipline.id)
        allow(controller).to receive(:current_user_classroom).and_return(recovery_classroom)

        patch :update, params: {
          id: school_term_recovery_diary_record.id,
          locale: 'pt-BR',
          school_term_recovery_diary_record: {
            step_id: school_term_recovery_diary_record.step_id,
            recorded_at: school_term_recovery_diary_record.recorded_at,
            recovery_diary_record_attributes: { id: recovery_diary_record.id }
          }
        }

        expect(ProductAnalytics).to have_received(:track).with(
          'recuperacao_lancada',
          tipo: 'etapa', acao: 'atualizado', turma_id: recovery_classroom.id, disciplina_id: discipline.id
        )
      end
    end

    context 'when the step is from another classroom calendar and nothing is saved' do
      it 'does not track the recovery' do
        allow(ProductAnalytics).to receive(:track)

        patch :update, params: {
          id: school_term_recovery_diary_record.id,
          locale: 'pt-BR',
          school_term_recovery_diary_record: {
            step_id: classroom.calendar.classroom_steps.first.id,
            recorded_at: school_term_recovery_diary_record.recorded_at,
            recovery_diary_record_attributes: { id: recovery_diary_record.id }
          }
        }

        expect(ProductAnalytics).not_to have_received(:track).with('recuperacao_lancada', any_args)
      end
    end
  end

  describe '#create' do
    let(:current_user) do
      create(:user, :with_user_role_administrator, current_classroom_id: classroom.id)
    end

    let(:recovery_classroom) do
      create(
        :classroom,
        :with_classroom_semester_steps,
        :score_type_numeric_and_concept_create_rule,
        :with_student_enrollment_classroom
      )
    end

    before do
      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:current_teacher_id).and_return(teacher.id)
      allow(controller).to receive(:require_allow_to_modify_prev_years).and_return(true)
    end

    context 'when the step is from another classroom calendar' do
      render_views

      it 'renders the form with the error and the students row' do
        expect(Honeybadger).not_to receive(:notify)

        post :create, params: {
          locale: 'pt-BR',
          school_term_recovery_diary_record: {
            step_id: classroom.calendar.classroom_steps.first.id,
            recorded_at: Date.current,
            recovery_diary_record_attributes: {
              unity_id: unity.id,
              classroom_id: recovery_classroom.id,
              discipline_id: discipline.id,
              recorded_at: Date.current
            }
          }
        }

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:new)
        expect(response.body).to include('nested-fields')
        expect(response.body).not_to include(I18n.t('errors.general.error'))
        expect(response.body).to include(step_error_message)
        expect(assigns(:school_term_recovery_diary_record).errors[:step_id]).to include(step_error_message)
      end
    end
  end

  describe '#test_setting' do
    context 'when teacher has multiple classrooms with different evaluation rules' do
      let(:recovery_classroom) do
        create(
          :classroom,
          :with_classroom_semester_steps,
          :score_type_numeric_and_concept_create_rule,
          :with_student_enrollment_classroom
        )
      end

      let(:recovery_diary_record) do
        create(
          :recovery_diary_record,
          :with_teacher_discipline_classroom,
          :with_students,
          classroom: recovery_classroom,
          discipline: discipline,
          teacher: teacher
        )
      end

      let(:school_term_recovery_diary_record) do
        create(:school_term_recovery_diary_record, recovery_diary_record: recovery_diary_record)
      end

      before do
        create(:teacher_discipline_classroom, teacher: teacher, classroom: recovery_classroom, discipline: discipline)

        controller.instance_variable_set(:@school_term_recovery_diary_record, school_term_recovery_diary_record)
      end

      it 'uses the classroom from the recovery record instead of current user classroom' do
        step = school_term_recovery_diary_record.step

        expect(TestSettingFetcher).to receive(:current).with(recovery_classroom, step)
        expect { controller.send(:test_setting) }.not_to raise_error
      end
    end
  end

  # Numa área do conhecimento que agrupa descritores, o professor tem o perfil na agrupadora e só
  # lança na disciplina real da área. A agrupadora continua valendo como a área inteira no filtro
  # padrão, e o lançamento feito na disciplina real continua alcançável para edição.
  describe 'when the teacher profile is on the grouper of a knowledge area that groups descriptors' do
    include_context 'teacher profile on a knowledge area grouper'

    let(:test_setting) { build_stubbed(:test_setting, number_of_decimal_places: 1) }

    def build_recovery(discipline)
      create(
        :recovery_diary_record,
        :with_students,
        :with_teacher_discipline_classroom,
        classroom: grouped_classroom,
        discipline: discipline,
        teacher: grouped_teacher
      )
    end

    let!(:grouper_record) do
      create(:school_term_recovery_diary_record, recovery_diary_record: build_recovery(grouper_discipline))
    end
    let!(:real_record) do
      create(:school_term_recovery_diary_record, recovery_diary_record: build_recovery(real_discipline))
    end

    it 'lists the real disciplines of the area and leaves the discipline of the new record empty' do
      get :new, params: { locale: 'pt-BR' }

      expect(assigns(:school_term_recovery_diary_record).recovery_diary_record.discipline_id).to be_nil
      expect(assigns(:disciplines)).to include(real_discipline)
      expect(assigns(:disciplines)).not_to include(grouper_discipline, unlinked_real_discipline)
    end

    it 'lists the records of the whole area with the grouper as the default filter' do
      get :index, params: { locale: 'pt-BR' }

      expect(assigns(:school_term_recovery_diary_records)).to include(grouper_record, real_record)
      expect(assigns(:filter).by_discipline_id).to eq(grouper_discipline.id)
    end

    it 'lists only the records of the discipline chosen in the filter' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: real_discipline.id } }

      expect(assigns(:school_term_recovery_diary_records)).to contain_exactly(real_record)
    end

    it 'keeps the record of the real discipline reachable for edition' do
      expect(StudentsInRecoveryFetcher).to receive(:new)
        .with(anything, grouped_classroom.id, real_discipline.id, anything, anything)
        .and_return(double(fetch: []))

      get :edit, params: { locale: 'pt-BR', id: real_record.id }

      expect(response).to have_http_status(:ok)
      expect(assigns(:disciplines)).to include(real_discipline)
    end
  end
end
