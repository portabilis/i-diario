require 'rails_helper'

RSpec.describe Api::V2::DailyFrequenciesController, type: :controller do
  around(:each) do |example|
    Entity.find_by_domain("test.host").using_connection do
      example.run
    end
  end

  before do
    allow(controller).to receive(:authenticate_api!)
  end

  describe 'POST #create' do
    context 'when classroom_id does not exist' do
      it 'returns not found json response' do
        params = {
          classroom_id: 0,
          discipline_id: 1,
          frequency_date: '2026-03-27',
          teacher_id: 1,
          format: 'json',
          locale: 'en'
        }

        post :create, params: params, xhr: true

        expect(response).to have_http_status(:not_found)
        expect(response.content_type).to include('application/json')
      end
    end

    context 'when the daily frequency is created' do
      let(:classroom) { create(:classroom) }
      let(:teacher) { create(:teacher) }
      let(:daily_frequency) do
        DailyFrequency.new(classroom_id: classroom.id, discipline_id: nil, frequency_date: Date.new(2017, 3, 1))
      end
      let(:params) do
        { classroom_id: classroom.id, frequency_date: '2017-03-01', teacher_id: teacher.id, format: 'json', locale: 'en' }
      end

      before do
        creator = instance_double(DailyFrequenciesCreator, find_or_create!: true, daily_frequencies: [daily_frequency])
        allow(DailyFrequenciesCreator).to receive(:new).and_return(creator)
        allow(controller).to receive(:frequency_params).and_return({})
        allow(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker)
        allow(AutomaticAbsencePostingEnqueuer).to receive(:call)
        allow(ProductAnalytics).to receive(:track)
      end

      it 'tracks the frequency as the user of the teacher' do
        user = create(:user, teacher: teacher)

        post :create, params: params, xhr: true

        expect(ProductAnalytics).to have_received(:track).with(
          'frequencia_registrada',
          user: user, turma_id: classroom.id, disciplina_id: nil, tipo_frequencia: 'geral',
          data_aula: Date.new(2017, 3, 1)
        )
      end

      # Sem o usuário de quem lançou, a ação cai no usuário 1 e o uso iria para outra pessoa
      it 'does not track when the user of the request cannot be resolved' do
        post :create, params: params, xhr: true

        expect(ProductAnalytics).not_to have_received(:track)
      end
    end
  end

  describe 'GET #index' do
    context 'when classroom_id does not exist' do
      it 'returns not found json response' do
        params = {
          classroom_id: 0,
          format: 'json',
          locale: 'en'
        }

        get :index, params: params, xhr: true

        expect(response).to have_http_status(:not_found)
        expect(response.content_type).to include('application/json')
      end
    end
  end
end
