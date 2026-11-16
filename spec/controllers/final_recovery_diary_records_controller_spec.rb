require 'rails_helper'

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

  def build_final_recovery(classroom, discipline, teacher)
    recovery_diary_record = create(
      :recovery_diary_record,
      :with_students,
      :with_teacher_discipline_classroom,
      classroom: classroom,
      discipline: discipline,
      teacher: teacher,
      recorded_at: recorded_at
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
end
