require 'rails_helper'

RSpec.describe AvaliationRecoveryLowestNotesController, type: :controller do
  render_views

  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) { create(:classroom, :with_classroom_semester_steps, :score_type_numeric_and_concept_create_rule) }
  let(:unity) { classroom.unity }
  let(:current_user) { create(:user, :with_user_role_administrator, current_classroom_id: classroom.id) }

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

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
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

  describe '#history' do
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
end
