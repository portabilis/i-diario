require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe AvaliationRecoveryLowestNotesController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) { create(:classroom, :with_classroom_semester_steps, :score_type_numeric_and_concept_create_rule) }
  let(:unity) { classroom.unity }
  let(:current_user) { create(:user, :with_user_role_administrator, current_classroom_id: classroom.id) }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  describe '#history' do
    render_views

    let(:recovery_diary_record) do
      create(
        :recovery_diary_record,
        :with_teacher_discipline_classroom,
        :with_students,
        classroom: classroom,
        discipline: discipline,
        teacher: teacher
      )
    end

    let!(:lowest_note) do
      create(:avaliation_recovery_lowest_note, recovery_diary_record: recovery_diary_record)
    end

    before do
      # O layout referencia os pacotes do webpack, que não são compilados no ambiente de teste.
      allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
      allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')

      sign_in(current_user)
      allow(controller).to receive(:authorize).and_return(true)
      allow(controller).to receive(:current_user_classroom).and_return(classroom)
      allow(controller).to receive(:current_user_discipline).and_return(discipline)
      allow(controller).to receive(:current_teacher).and_return(teacher)
      allow(controller).to receive(:current_unity).and_return(unity)
    end

    it 'renders the history of the recovery of the lowest note' do
      get :history, params: { locale: 'pt-BR', id: lowest_note.id }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('id="history"')
    end

    it 'authorizes the record through the policy' do
      get :history, params: { locale: 'pt-BR', id: lowest_note.id }

      expect(controller).to have_received(:authorize).with(lowest_note)
    end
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
