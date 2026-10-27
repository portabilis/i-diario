require 'rails_helper'

RSpec.describe ObservationDiaryRecordsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  let(:unity) { create(:unity) }
  let(:current_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:school_calendar) {
    create(
      :school_calendar,
      :with_trimester_steps,
      unity: unity
    )
  }

  let(:user) do
    create(
      :user_with_user_role,
      admin: false,
      teacher_id: current_teacher.id,
      current_unity_id: unity.id,
      current_school_year: classroom.year,
      current_classroom_id: classroom.id,
      current_discipline_id: discipline.id
    )
  end

  let(:classroom) {
    create(
      :classroom,
      :score_type_numeric,
      :with_teacher_discipline_classroom,
      teacher: current_teacher,
      discipline: discipline,
      school_calendar: school_calendar,
      year: school_calendar.year,
      unity: unity
    )
  }

  let(:observation_diary_record) {
    create(
      :observation_diary_record,
      :with_notes,
      teacher: current_teacher,
      classroom: classroom,
      discipline: discipline,
      school_calendar: school_calendar,
    )
  }

  let(:another_observation_diary_record) {
    create(
      :observation_diary_record,
      :with_notes,
      teacher: current_teacher,
      classroom: classroom,
      discipline: discipline,
      school_calendar: school_calendar,
      date: Date.current - 1.week
    )
  }

  let(:params) {
    {
      locale: 'pt-BR',
      format: 'json',
      observation_diary_record: {
        discipline_id: discipline.id,
        classroom_id: classroom,
        unity_id: unity.id,
        school_calendar_id: school_calendar.id,
        teacher_id: current_teacher.id,
        date: observation_diary_record.date,
        notes_attributes: {
          "0": {
            id: observation_diary_record.notes.first.id,
            description: 'test',
            student_ids: []
          }
        }
      }
    }
  }

  before(:each) do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    request.env['REQUEST_PATH'] = '/observation_diary_records'
  end

  describe 'GET observation_diary_records#index' do
    context 'without filter' do
      before do
        get :index, params: { locale: 'pt-BR' }
      end

      it 'lists all records' do
        expect(assigns(:observation_diary_records)).to include(observation_diary_record)
      end
    end

    context 'with discipline filter' do
      context 'when the discipline exists' do
        before do
          get :index, params: { locale: 'pt-BR', filter: { by_discipline: discipline.id } }
        end

        it 'lists the records by discipline' do
          expect(assigns(:observation_diary_records)).to eq([observation_diary_record])
        end
      end

      context 'without discipline' do
        let(:nil_discipline) { nil }

        before do
          get :index, params: { locale: 'pt-BR', filter: { by_discipline: nil_discipline } }
        end

        it 'lists all records' do
          expect(assigns(:observation_diary_records))
            .to include(observation_diary_record, another_observation_diary_record)
        end
      end
    end

    context 'when the filter is a scalar value' do
      before do
        get :index, params: { locale: 'pt-BR', filter: 'abc' }
      end

      it 'renders the list without filter' do
        expect(response).to have_http_status(:ok)
        expect(assigns(:observation_diary_records)).to include(observation_diary_record)
        expect(assigns(:filter).by_classroom).to eq(classroom.id)
      end
    end

    context 'when the filter is a list' do
      before do
        get :index, params: { locale: 'pt-BR', filter: ['abc'] }
      end

      it 'renders the list without filter' do
        expect(response).to have_http_status(:ok)
        expect(assigns(:observation_diary_records)).to include(observation_diary_record)
      end
    end
  end

  describe 'PATCH discipline_teaching_plans#update' do
    context 'when a record does not have a discipline' do
      it 'allows to save a new discipline' do
        allow(observation_diary_record).to receive(:can_update?).and_return(true)
        observation_diary_record.update(discipline_id: nil)

        params[:observation_diary_record][:discipline_id] = discipline.id
        params[:id] = observation_diary_record.id
        request.headers['CONTENT_TYPE'] = 'application/json'
        patch :update, params: params.merge(params)
        expect(ObservationDiaryRecord.find(observation_diary_record.id).discipline_id).to eq(discipline.id)
      end
    end

  end

  # Alcance sobre o registro: administrador alcança qualquer um, servidor os das turmas da unidade
  # do papel atual e professor o próprio registro ou o da turma e disciplina em que tem vínculo
  # ativo em teacher_discipline_classrooms. O rescue_from Exception da ApplicationController também
  # redireciona para a raiz e sem flash[:error], então a negação confere o flash para não passar
  # quando a action estoura em vez de negar.
  describe 'record reach' do
    before do
      # O stub global de authorize esconde a policy: estes exemplos exercitam a autorização
      allow(controller).to receive(:authorize).and_call_original
    end

    def grant_change_permission(target_user)
      create(
        :role_permission,
        role: target_user.current_user_role.role,
        feature: 'observation_diary_records',
        permission: Permissions::CHANGE
      )
    end

    def teacher_user(record_teacher)
      create(
        :user_with_user_role,
        admin: false,
        teacher_id: record_teacher.id,
        current_unity_id: unity.id,
        current_school_year: classroom.year,
        current_classroom_id: classroom.id,
        current_discipline_id: discipline.id
      ).tap { |created| grant_change_permission(created) }
    end

    def employee_user(employee_unity)
      employee_role = create(
        :user_role,
        unity: employee_unity,
        role: create(:role, access_level: AccessLevel::EMPLOYEE)
      )

      create(:user, admin: false, current_classroom_id: classroom.id).tap do |employee|
        employee.user_roles << employee_role
        employee.current_user_role = employee_role
        employee.save!
        grant_change_permission(employee)
      end
    end

    def sign_in_as(other_user, teacher: nil)
      sign_out(user)
      sign_in(other_user)
      allow(controller).to receive(:current_teacher).and_return(teacher)
      allow(controller).to receive(:current_teacher_id).and_return(teacher&.id)
    end

    def expect_denied
      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(I18n.t('pundit.default'))
    end

    context 'when the current teacher has no link to the record classroom and discipline' do
      let(:unlinked_teacher) { create(:teacher) }

      before do
        observation_diary_record
        sign_in_as(teacher_user(unlinked_teacher), teacher: unlinked_teacher)
      end

      it 'denies edit' do
        get :edit, params: { locale: 'pt-BR', id: observation_diary_record.id }

        expect_denied
      end

      it 'denies update and keeps the notes' do
        patch :update, params: params.merge(id: observation_diary_record.id)

        expect_denied
        expect(observation_diary_record.notes.first.reload.description).not_to eq('test')
      end

      it 'denies destroy and keeps the record' do
        delete :destroy, params: { locale: 'pt-BR', id: observation_diary_record.id }

        expect_denied
        expect(ObservationDiaryRecord.exists?(observation_diary_record.id)).to be true
      end
    end

    context 'when the current teacher is linked to the record classroom and discipline' do
      let(:linked_teacher) { create(:teacher) }

      before do
        observation_diary_record
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          discipline: discipline,
          teacher: linked_teacher
        )
        sign_in_as(teacher_user(linked_teacher), teacher: linked_teacher)
      end

      it 'allows edit' do
        get :edit, params: { locale: 'pt-BR', id: observation_diary_record.id }

        expect(response).to have_http_status(:ok)
      end
    end

    context 'when the current teacher owns the record without an active link' do
      before do
        observation_diary_record
        grant_change_permission(user)
        TeacherDisciplineClassroom.where(teacher_id: current_teacher.id).update_all(active: false)
      end

      it 'allows edit' do
        get :edit, params: { locale: 'pt-BR', id: observation_diary_record.id }

        expect(response).to have_http_status(:ok)
      end
    end

    context 'when the current teacher is linked to the record classroom but not to the discipline' do
      let(:classroom_teacher) { create(:teacher) }

      before do
        observation_diary_record
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          discipline: create(:discipline),
          teacher: classroom_teacher
        )
        sign_in_as(teacher_user(classroom_teacher), teacher: classroom_teacher)
      end

      it 'denies edit' do
        get :edit, params: { locale: 'pt-BR', id: observation_diary_record.id }

        expect_denied
      end
    end

    # Regra de negócio: o lançamento antigo pode não ter disciplina (o model só exige no create),
    # e aí o alcance é o vínculo com a turma
    context 'when the record has no discipline' do
      let(:classroom_teacher) { create(:teacher) }

      before do
        observation_diary_record.current_user = user
        observation_diary_record.update!(discipline_id: nil)
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          discipline: discipline,
          teacher: classroom_teacher
        )
        sign_in_as(teacher_user(classroom_teacher), teacher: classroom_teacher)
      end

      it 'allows edit through the classroom link' do
        get :edit, params: { locale: 'pt-BR', id: observation_diary_record.id }

        expect(response).to have_http_status(:ok)
      end
    end

    context 'when the user is an employee of another unity' do
      before do
        observation_diary_record
        sign_in_as(employee_user(create(:unity)), teacher: current_teacher)
      end

      it 'denies edit' do
        get :edit, params: { locale: 'pt-BR', id: observation_diary_record.id }

        expect_denied
      end
    end

    context 'when the user is an employee of the record unity' do
      before do
        observation_diary_record
        sign_in_as(employee_user(unity), teacher: current_teacher)
      end

      it 'allows edit' do
        get :edit, params: { locale: 'pt-BR', id: observation_diary_record.id }

        expect(response).to have_http_status(:ok)
      end
    end
  end
end
