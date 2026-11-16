require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe AvaliationRecoveryLowestNotesController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  around(:each) { |example| entity.using_connection { example.run } }

  let(:unity) { create(:unity) }
  let(:teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) { create(:classroom, :score_type_numeric_and_concept, :with_classroom_semester_steps) }
  let(:user) do
    create(
      :user,
      :with_user_role_teacher,
      admin: false,
      teacher: teacher,
      current_school_year: classroom.year,
      current_classroom_id: classroom.id,
      current_discipline_id: discipline.id
    )
  end

  before do
    create(:teacher_discipline_classroom, teacher: teacher, discipline: discipline, classroom: classroom)

    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_user_classroom).and_return(classroom)
    allow(controller).to receive(:current_user_discipline).and_return(discipline)
    allow(controller).to receive(:current_teacher).and_return(teacher)
    allow(controller).to receive(:current_teacher_id).and_return(teacher.id)
    allow(controller).to receive(:current_unity).and_return(classroom.unity)
  end

  # Numa área do conhecimento que agrupa descritores, o professor tem o perfil na agrupadora e só
  # lança na disciplina real da área. A agrupadora continua valendo como a área inteira no filtro
  # padrão.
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
      create(:avaliation_recovery_lowest_note, recovery_diary_record: build_recovery(grouper_discipline))
    end
    let!(:real_record) do
      create(:avaliation_recovery_lowest_note, recovery_diary_record: build_recovery(real_discipline))
    end

    before do
      allow(controller).to receive(:current_test_setting).and_return(test_setting)
    end

    it 'lists the real disciplines of the area and leaves the discipline of the new record empty' do
      get :new, params: { locale: 'pt-BR' }

      expect(assigns(:lowest_note_recovery).recovery_diary_record.discipline_id).to be_nil
      expect(assigns(:disciplines)).to include(real_discipline)
      expect(assigns(:disciplines)).not_to include(grouper_discipline, unlinked_real_discipline)
    end

    it 'lists the records of the whole area with the grouper as the default filter' do
      get :index, params: { locale: 'pt-BR' }

      expect(assigns(:lowest_note_recoverys)).to include(grouper_record, real_record)
      expect(assigns(:filter).by_discipline_id).to eq(grouper_discipline.id)
    end

    it 'lists only the records of the discipline chosen in the filter' do
      get :index, params: { locale: 'pt-BR', filter: { by_discipline_id: real_discipline.id } }

      expect(assigns(:lowest_note_recoverys)).to contain_exactly(real_record)
    end

    it 'answers that the step has a recovery in the real discipline of the area' do
      get :exists_recovery_on_step, params: {
        locale: 'pt-BR',
        classroom_id: grouped_classroom.id,
        step_id: real_record.step_id,
        discipline_id: real_discipline.id,
        format: :json
      }

      expect(JSON.parse(response.body)).to eq(true)
    end

    it 'answers that the step has no recovery in a real discipline without one' do
      get :exists_recovery_on_step, params: {
        locale: 'pt-BR',
        classroom_id: grouped_classroom.id,
        step_id: real_record.step_id,
        discipline_id: unlinked_real_discipline.id,
        format: :json
      }

      expect(JSON.parse(response.body)).to eq(false)
    end
  end
end
