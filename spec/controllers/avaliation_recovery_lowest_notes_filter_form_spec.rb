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

  let(:recorded_at) { lowest_note.recorded_at.strftime('%d/%m/%Y') }
  let(:other_date) { (lowest_note.recorded_at + 1.day).strftime('%d/%m/%Y') }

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

  def filter_input(input_id)
    input = Nokogiri::HTML(response.body).at_css("##{input_id}")
    raise "input ##{input_id} not found in the response" if input.nil?

    input
  end

  describe '#index date filter' do
    # O nome do campo é o que o formulário envia de volta: com outro nome o filtro é
    # recusado em silêncio e a listagem volta sem recorte.
    it 'names the date input after the scope the model answers' do
      get :index, params: { locale: 'pt-BR', filter: { by_recorded_at: recorded_at } }

      expect(response).to have_http_status(:ok)
      expect(filter_input('filter_by_recorded_at')['name']).to eq('filter[by_recorded_at]')
      expect(filter_input('filter_by_recorded_at')['value']).to eq(recorded_at)
    end

    it 'narrows the list by the date of the record' do
      get :index, params: { locale: 'pt-BR', filter: { by_recorded_at: recorded_at } }

      expect(assigns(:lowest_note_recoverys)).to include(lowest_note)

      get :index, params: { locale: 'pt-BR', filter: { by_recorded_at: other_date } }

      expect(assigns(:lowest_note_recoverys)).to be_empty
    end
  end
end
