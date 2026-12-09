require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe FinalRecoveryDiaryRecordsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity) }
  let(:classroom) { create(:classroom, :score_type_numeric, unity: unity) }
  let(:other_classroom) { create(:classroom, :score_type_numeric, unity: unity) }
  let(:teacher) { create(:teacher) }
  let(:other_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:other_discipline) { create(:discipline) }
  let(:recorded_at) { school_calendar.steps.last.start_at + 1.day }
  let(:user) do
    create(
      :user,
      :with_user_role_teacher,
      admin: false,
      teacher: teacher,
      current_classroom_id: classroom.id,
      current_discipline_id: discipline.id
    )
  end

  def build_final_recovery(classroom, discipline, teacher, date = recorded_at)
    recovery_diary_record = create(
      :recovery_diary_record,
      :with_students,
      :with_teacher_discipline_classroom,
      classroom: classroom,
      discipline: discipline,
      teacher: teacher,
      recorded_at: date
    )

    create(
      :final_recovery_diary_record,
      recovery_diary_record: recovery_diary_record,
      school_calendar: school_calendar
    )
  end

  let!(:discipline_link) do
    create(:teacher_discipline_classroom, teacher: teacher, discipline: discipline, classroom: classroom)
  end
  let!(:other_discipline_link) do
    create(:teacher_discipline_classroom, teacher: teacher, discipline: other_discipline, classroom: classroom)
  end

  let!(:discipline_record) { build_final_recovery(classroom, discipline, teacher) }
  let!(:other_discipline_record) { build_final_recovery(classroom, other_discipline, teacher) }
  let!(:other_teacher_record) { build_final_recovery(other_classroom, discipline, other_teacher) }

  before do
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_user_classroom).and_return(classroom)
    allow(controller).to receive(:current_user_discipline).and_return(discipline)
    allow(controller).to receive(:current_teacher).and_return(teacher)
    allow(controller).to receive(:current_teacher_id).and_return(teacher.id)
    allow(controller).to receive(:current_unity).and_return(unity)
    allow(controller).to receive(:current_school_year).and_return(classroom.year)

    sign_in(user)
  end

  describe '#index' do
    it 'lists the records of the profile classroom and discipline by default' do
      get :index, params: { locale: 'pt-BR' }

      expect(assigns(:final_recovery_diary_records)).to contain_exactly(discipline_record)
    end

    it 'filters by the discipline chosen in the filter' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: other_discipline.id } }

      expect(assigns(:final_recovery_diary_records)).to contain_exactly(other_discipline_record)
    end

    it 'filters by the recorded date' do
      get :index, params: { locale: 'pt-BR', filter: { by_recorded_at: I18n.l(recorded_at, format: '%d/%m/%Y') } }

      expect(assigns(:final_recovery_diary_records)).to contain_exactly(discipline_record)
    end

    it 'returns nothing when the recorded date does not match' do
      get :index, params: { locale: 'pt-BR', filter: { by_recorded_at: I18n.l(recorded_at - 1.day, format: '%d/%m/%Y') } }

      expect(assigns(:final_recovery_diary_records)).to be_empty
    end

    it 'ignores filter keys that are not filtered by the controller' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: discipline.id, unknown_key: 'x' } }

      expect(assigns(:final_recovery_diary_records)).to contain_exactly(discipline_record)
    end

    it 'paginates the list' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: '' }, per: 1 }

      expect(assigns(:final_recovery_diary_records).to_a.size).to eq(1)
    end

    it 'lists the records of every discipline of the classroom when the discipline filter is empty' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: '' } }

      expect(assigns(:final_recovery_diary_records)).to contain_exactly(discipline_record, other_discipline_record)
    end

    it 'does not list the records of another teacher' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: '' } }

      expect(assigns(:final_recovery_diary_records)).not_to include(other_teacher_record)
    end
  end

  # Numa área do conhecimento que agrupa descritores, o professor tem o perfil na agrupadora e só
  # lança na disciplina real da área. A agrupadora continua valendo como a área inteira no filtro
  # padrão, inclusive na segunda filtragem da listagem (apply_scopes e filter_from_params).
  describe 'when the teacher profile is on the grouper of a knowledge area that groups descriptors' do
    include_context 'teacher profile on a knowledge area grouper'

    let(:grouped_classroom) { create(:classroom, :score_type_numeric) }
    let(:school_calendar) { create(:school_calendar, :with_one_step, unity: grouped_classroom.unity) }
    let(:recorded_at) { school_calendar.steps.last.start_at + 1.day }

    let(:later_recorded_at) { recorded_at + 1.day }
    let!(:grouper_record) do
      build_final_recovery(grouped_classroom, grouper_discipline, grouped_teacher, later_recorded_at)
    end
    let!(:real_record) { build_final_recovery(grouped_classroom, real_discipline, grouped_teacher) }

    before do
      allow(controller).to receive(:test_setting)
        .and_return(build_stubbed(:test_setting, number_of_decimal_places: 1))
    end

    it 'lists the real disciplines of the area and leaves the discipline of the new record empty' do
      get :new, params: { locale: 'pt-BR' }

      expect(assigns(:final_recovery_diary_record).recovery_diary_record.discipline_id).to be_nil
      expect(assigns(:disciplines)).to include(real_discipline)
      expect(assigns(:disciplines)).not_to include(grouper_discipline, unlinked_real_discipline)
    end

    it 'lists the records of the whole area with the grouper as the default filter' do
      get :index, params: { locale: 'pt-BR' }

      expect(assigns(:final_recovery_diary_records)).to include(grouper_record, real_record)
      expect(assigns(:filter).by_discipline_id).to eq(grouper_discipline.id)
    end

    it 'lists only the records of the discipline chosen in the filter' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: real_discipline.id } }

      expect(assigns(:final_recovery_diary_records)).to contain_exactly(real_record)
    end

    it 'keeps the records of the area in the second filtering of the listing' do
      get :index, params: {
        locale: 'pt-BR',
        filter: {
          by_discipline_id: grouper_discipline.id,
          by_recorded_at: I18n.l(real_record.recovery_diary_record.recorded_at, format: '%d/%m/%Y')
        }
      }

      expect(assigns(:final_recovery_diary_records)).to contain_exactly(real_record)
    end

    context 'when an admin edits a record' do
      render_views

      before do
        allow(controller).to receive(:current_user).and_return(grouped_user)
        allow(grouped_user).to receive(:current_role_is_admin_or_employee?).and_return(true)
        allow(controller).to receive(:fetch_final_recoveries_by_classroom).and_return([])
        allow(controller).to receive(:fetch_student_in_final_recovery) { |student_id| Student.find(student_id) }
        allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
        allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
      end

      it 'keeps the discipline field locked on the discipline of the record' do
        get :edit, params: { locale: 'pt-BR', id: grouper_record.id }

        expect(response).to have_http_status(:ok)

        input = Nokogiri::HTML(response.body).at_css(
          'input[name="final_recovery_diary_record[recovery_diary_record_attributes][discipline_id]"]'
        )

        expect(input['readonly']).to eq('readonly')
        expect(input['value']).to eq(grouper_discipline.id.to_s)
      end
    end
  end
end
