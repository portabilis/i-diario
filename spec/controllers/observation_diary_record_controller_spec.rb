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

    context 'when the discipline belongs to a knowledge area that groups descriptors' do
      let(:knowledge_area) { create(:knowledge_area, group_descriptors: true) }
      let(:grouper) do
        create(:discipline, grouper: true, knowledge_area: knowledge_area, api_code: "grouper:#{knowledge_area.id}")
      end
      let(:descriptor) { create(:discipline, descriptor: true, knowledge_area: knowledge_area) }
      let(:other_area_discipline) { create(:discipline) }
      let(:discipline) { descriptor }

      let!(:grouper_record) { create_observation_diary_record_for(grouper) }
      let!(:descriptor_record) { create_observation_diary_record_for(descriptor) }
      let!(:other_area_record) { create_observation_diary_record_for(other_area_discipline) }

      # O vínculo do professor com a disciplina é exigido para gravar o registro nela
      def create_observation_diary_record_for(discipline)
        create(:teacher_discipline_classroom, teacher: current_teacher, classroom: classroom, discipline: discipline)
        create(
          :observation_diary_record,
          :with_notes,
          teacher: current_teacher,
          classroom: classroom,
          school_calendar: school_calendar,
          discipline: discipline
        )
      end

      context 'when the teacher profile is on the descriptor' do
        before do
          get :index, params: { locale: 'pt-BR' }
        end

        it 'lists the records of the grouper and of the descriptors of the area' do
          expect(assigns(:observation_diary_records)).to contain_exactly(grouper_record, descriptor_record)
        end

        it 'keeps the selected discipline in the filter' do
          expect(assigns(:filter).by_discipline).to eq(descriptor.id)
        end
      end

      context 'when the admin profile is on the grouper' do
        let(:user) do
          create(
            :user,
            :with_user_role_administrator,
            assumed_teacher_id: current_teacher.id,
            current_unity_id: unity.id,
            current_school_year: classroom.year,
            current_classroom_id: classroom.id,
            current_discipline_id: grouper.id
          )
        end

        before do
          get :index, params: { locale: 'pt-BR' }
        end

        it 'lists the records of the grouper and of the descriptors of the area' do
          expect(assigns(:observation_diary_records)).to contain_exactly(grouper_record, descriptor_record)
        end
      end

      context 'when the filter is a discipline of an area that does not group descriptors' do
        before do
          get :index, params: { locale: 'pt-BR', filter: { by_discipline: other_area_discipline.id } }
        end

        it 'lists only the records of that discipline' do
          expect(assigns(:observation_diary_records)).to eq([other_area_record])
        end
      end

      context 'when the filter is a discipline that does not exist' do
        let(:missing_discipline_id) { Discipline.maximum(:id).to_i + 1 }

        before do
          get :index, params: { locale: 'pt-BR', filter: { by_discipline: missing_discipline_id } }
        end

        it 'lists no records' do
          expect(assigns(:observation_diary_records)).to be_empty
        end
      end

      context 'when the filter is the blank option of the select' do
        before do
          get :index, params: { locale: 'pt-BR', filter: { by_discipline: Select2Input::EMPTY_ELEMENT_ID } }
        end

        # A opção em branco equivale a não filtrar: a listagem fica com as disciplinas do perfil,
        # e não com a disciplina escolhida no select
        it 'lists the records of all disciplines of the profile' do
          expect(assigns(:observation_diary_records))
            .to contain_exactly(grouper_record, descriptor_record, other_area_record)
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

  describe 'POST observation_diary_records#create' do
    let(:create_params) do
      {
        locale: 'pt-BR',
        observation_diary_record: {
          discipline_id: discipline.id,
          classroom_id: classroom.id,
          unity_id: unity.id,
          school_calendar_id: school_calendar.id,
          teacher_id: current_teacher.id,
          date: observation_diary_record.date,
          notes_attributes: {
            '0' => {
              description: 'test',
              student_ids: ''
            }
          }
        }
      }
    end

    # O índice único do banco conta também os registros descartados, e a validação de unicidade não:
    # o registro descartado no mesmo dia, turma, professor e componente passa pela validação e morre
    # na gravação, que é o mesmo ponto em que dois envios simultâneos colidem.
    context 'when a discarded record already exists for the same day' do
      before do
        observation_diary_record.update_column(:discarded_at, Time.current)
      end

      it 'renders the form again' do
        post :create, params: create_params

        expect(response).to render_template(:new)
      end

      it 'adds the taken error to the date' do
        post :create, params: create_params

        expect(assigns(:observation_diary_record).errors.details[:date]).to include(error: :taken)
      end

      it 'does not create another record' do
        expect { post :create, params: create_params }
          .not_to change { ObservationDiaryRecord.with_discarded.count }
      end
    end
  end
end
