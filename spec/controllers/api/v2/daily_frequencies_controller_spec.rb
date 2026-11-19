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
        # Com a escola: o serializer da resposta lê o nome dela, e sem isso a ação termina em erro
        DailyFrequency.new(
          classroom_id: classroom.id, unity_id: classroom.unity_id, discipline_id: nil,
          frequency_date: Date.new(2017, 3, 1)
        )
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

        expect(response).to have_http_status(:ok)
        expect(ProductAnalytics).to have_received(:track).with(
          'frequencia_registrada',
          user: user, classroom: classroom, turma_id: classroom.id, disciplina_id: nil,
          tipo_frequencia: 'geral', data_aula: Date.new(2017, 3, 1)
        )
      end

      # Sem o usuário de quem lançou, a ação cai no usuário 1 e o uso iria para outra pessoa. O usuário
      # 1 precisa existir: sem ele a requisição termina em 404 antes de chegar ao disparo.
      it 'does not track when the user of the request cannot be resolved' do
        User.find_by(id: 1) || create(:user, id: 1)

        post :create, params: params, xhr: true

        expect(response).to have_http_status(:ok)
        expect(ProductAnalytics).not_to have_received(:track)
      end
    end

    # Sem stub do disparo: o job enfileirado é o que vai para o PostHog.
    context 'when the teacher works at a school other than the one of the current profile' do
      let(:secrets) { Rails.application.secrets }
      let(:teacher) { create(:teacher) }
      let(:classroom) do
        create(:classroom, :with_teacher_discipline_classroom, :with_classroom_semester_steps,
               :with_student_enrollment_classroom, teacher: teacher)
      end
      let(:profile_unity) { create(:unity) }
      let!(:user) do
        create(:user, :with_user_role_teacher, teacher: teacher, current_unity_id: profile_unity.id,
                                               current_school_year: classroom.year - 2)
      end

      before do
        Sidekiq::Worker.clear_all
        allow(secrets).to receive(:posthog_api_key).and_return('phc_test')
        allow(secrets).to receive(:posthog_host).and_return('https://posthog.example.com')
        allow(secrets).to receive(:posthog_identity_secret).and_return('identity-secret')
        allow(secrets).to receive(:posthog_disabled_events).and_return(nil)
        allow(secrets).to receive(:posthog_enabled).and_return(true)
        allow(secrets).to receive(:posthog_environment).and_return(nil)
        allow(UniqueDailyFrequencyStudentsCreator).to receive(:call_worker)
        allow(AutomaticAbsencePostingEnqueuer).to receive(:call)
      end

      it 'sends the school and the year of the classroom, with the api origin' do
        post :create, params: { classroom_id: classroom.id, teacher_id: teacher.id, format: 'json', locale: 'en' },
                      xhr: true

        expect(response).to have_http_status(:ok)
        expect(ProductAnalyticsWorker.jobs.size).to eq(1)

        event = ProductAnalyticsWorker.jobs.first['args'].first

        expect(event['event']).to eq('frequencia_registrada')
        expect(event['distinct_id']).to eq(ProductAnalytics.distinct_id(Entity.current, user))
        expect(event['properties']).to include(
          'entidade_id' => Entity.current.id,
          'escola_id' => classroom.unity_id,
          'escola_nome' => classroom.unity.name,
          'ano_letivo' => classroom.year,
          'origem' => 'api',
          'turma_id' => classroom.id
        )
      end

      # Quem lança pelo aplicativo pode nunca ter escolhido perfil na web
      it 'sends the event of a teacher without a current profile as sem_perfil' do
        user.update_columns(current_user_role_id: nil)

        post :create, params: { classroom_id: classroom.id, teacher_id: teacher.id, format: 'json', locale: 'en' },
                      xhr: true

        expect(response).to have_http_status(:ok)
        expect(ProductAnalyticsWorker.jobs.size).to eq(1)
        expect(ProductAnalyticsWorker.jobs.first['args'].first['properties']).to include(
          'perfil_acesso' => 'sem_perfil', 'escola_id' => classroom.unity_id, 'ano_letivo' => classroom.year,
          'origem' => 'api'
        )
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
