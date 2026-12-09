# frozen_string_literal: true

require 'rails_helper'

# Cada evento de uso sai do ramo de sucesso da ação e não sai quando o registro não é gravado.
# O save é o ponto controlado: o que se testa aqui é o ramo do controller, não a validação do model.
RSpec.describe LessonsBoardsController, type: :controller do
  include_context 'with a teacher tracked by product analytics'

  let(:lessons_board) { create(:lessons_board) }

  def update_board(saved)
    allow_any_instance_of(LessonsBoard).to receive(:save).and_return(saved)
    allow_any_instance_of(LessonsBoard).to receive(:duplicated?).and_return(false)
    put :update, params: { locale: 'pt-BR', id: lessons_board.id, lessons_board: { period: lessons_board.period } }
  end

  it 'tracks the saved lessons board' do
    update_board(true)

    expect_tracked(
      'quadro_de_aulas_salvo',
      acao: 'atualizado', turma_id: lessons_board.classroom_id, periodo: lessons_board.period
    )
  end

  it 'does not track a lessons board that was not saved' do
    update_board(false)

    expect_not_tracked('quadro_de_aulas_salvo')
  end
end

RSpec.describe DisciplineTeachingPlansController, type: :controller do
  include_context 'with a teacher tracked by product analytics'

  let(:discipline_teaching_plan) do
    teaching_plan = create(:teaching_plan, :with_teacher_discipline_classroom, objectives: [])

    create(:discipline_teaching_plan, teaching_plan: teaching_plan)
  end

  def update_plan(saved)
    allow_any_instance_of(DisciplineTeachingPlan).to receive(:save).and_return(saved)
    put :update, params: {
      locale: 'pt-BR',
      id: discipline_teaching_plan.id,
      discipline_teaching_plan: { teaching_plan_attributes: { id: discipline_teaching_plan.teaching_plan_id } }
    }
  end

  it 'tracks the saved teaching plan with its year' do
    update_plan(true)

    expect_tracked(
      'plano_de_ensino_salvo',
      acao: 'atualizado', tipo: 'disciplina', ano: discipline_teaching_plan.teaching_plan.year
    )
  end

  it 'does not track a teaching plan that was not saved' do
    update_plan(false)

    expect_not_tracked('plano_de_ensino_salvo')
  end

  it 'tracks the copy request with the target year' do
    allow(user).to receive(:can_change?).and_return(true)
    allow(controller).to receive(:current_user).and_return(user)
    allow_any_instance_of(CopyDisciplineTeachingPlanForm).to receive(:valid?).and_return(true)
    allow(CopyDisciplineTeachingPlanWorker).to receive(:perform_in)

    post :do_copy, params: {
      locale: 'pt-BR',
      id: discipline_teaching_plan.id,
      copy_discipline_teaching_plan_form: {
        id: discipline_teaching_plan.id, year: '2018', unities_ids: unity.id.to_s, grades_ids: ''
      }
    }

    expect_tracked('plano_de_ensino_salvo', acao: 'copiado', tipo: 'disciplina', ano: 2018)
  end
end

RSpec.describe DisciplineLessonPlansController, type: :controller do
  include_context 'with a teacher tracked by product analytics'

  let(:discipline_lesson_plan) { create(:discipline_lesson_plan, :with_teacher_discipline_classroom) }

  def update_plan(saved)
    allow_any_instance_of(DisciplineLessonPlan).to receive(:save).and_return(saved)
    allow(controller).to receive(:fetch_disciplines_by_classroom)
    put :update, params: {
      locale: 'pt-BR',
      id: discipline_lesson_plan.id,
      discipline_lesson_plan: { lesson_plan_attributes: { id: discipline_lesson_plan.lesson_plan_id } }
    }
  end

  it 'tracks the saved lesson plan' do
    update_plan(true)

    expect_tracked(
      'plano_de_aula_salvo',
      acao: 'atualizado', tipo: 'disciplina',
      turma_id: discipline_lesson_plan.lesson_plan.classroom_id, disciplina_id: discipline_lesson_plan.discipline_id
    )
  end

  it 'does not track a lesson plan that was not saved' do
    update_plan(false)

    expect_not_tracked('plano_de_aula_salvo')
  end
end

RSpec.describe ObservationDiaryRecordsController, type: :controller do
  include_context 'with a teacher tracked by product analytics'

  let(:observation_diary_record) { create(:observation_diary_record, :with_teacher_discipline_classroom, :with_notes) }

  def update_record(saved)
    allow_any_instance_of(ObservationDiaryRecord).to receive(:save).and_return(saved)
    put :update, params: {
      locale: 'pt-BR', id: observation_diary_record.id,
      observation_diary_record: { date: observation_diary_record.date }
    }
  end

  it 'tracks the saved observation diary without its text' do
    update_record(true)

    expect_tracked(
      'diario_de_observacao_salvo',
      acao: 'atualizado', turma_id: observation_diary_record.classroom_id,
      disciplina_id: observation_diary_record.discipline_id
    )
  end

  it 'does not track an observation diary that was not saved' do
    update_record(false)

    expect_not_tracked('diario_de_observacao_salvo')
  end
end

RSpec.describe AvaliationsController, type: :controller do
  include_context 'with a teacher tracked by product analytics'

  let(:avaliation) { create(:avaliation, :with_teacher_discipline_classroom) }

  def update_avaliation(saved)
    allow(controller).to receive(:resource).and_return(avaliation)
    allow(avaliation).to receive(:save).and_return(saved)
    allow(controller).to receive(:fetch_edit_form_options)
    patch :update, params: {
      locale: 'pt-BR', id: avaliation.id,
      avaliation: { test_date: I18n.l(avaliation.test_date), grade_ids: avaliation.grade_ids.join(',') }
    }
  end

  it 'tracks the saved avaliation' do
    update_avaliation(true)

    expect_tracked(
      'avaliacao_cadastrada',
      acao: 'atualizado', turma_id: avaliation.classroom_id, disciplina_id: avaliation.discipline_id,
      multiplas_turmas: false
    )
  end

  it 'does not track an avaliation that was not saved' do
    update_avaliation(false)

    expect_not_tracked('avaliacao_cadastrada')
  end
end

RSpec.describe DailyNotesController, type: :controller do
  include_context 'with a teacher tracked by product analytics'

  let(:daily_note) { create(:daily_note) }

  def update_note(saved)
    allow_any_instance_of(DailyNote).to receive(:save).and_return(saved)
    allow(controller).to receive(:authorize_classroom_reach)
    allow(controller).to receive(:reload_students_list)
    allow(controller).to receive(:destroy_students_not_found)
    allow(controller).to receive(:check_duplicate_enrolled_students)
    put :update, params: {
      locale: 'pt-BR', id: daily_note.id, daily_note: { students_attributes: { '0' => { note: '' } } }
    }
  end

  it 'tracks the saved notes' do
    update_note(true)

    expect_tracked(
      'notas_lancadas',
      tipo: 'numerica', acao: 'atualizado', turma_id: daily_note.classroom_id, disciplina_id: daily_note.discipline_id
    )
  end

  it 'does not track notes that were not saved' do
    update_note(false)

    expect_not_tracked('notas_lancadas')
  end
end

RSpec.describe ConceptualExamsController, type: :controller do
  include_context 'with a teacher tracked by product analytics'

  let(:conceptual_exam) do
    exam = build(
      :conceptual_exam, :with_student_enrollment_classroom, classroom: classroom, teacher_id: current_teacher.id
    )
    exam.conceptual_exam_values.build(discipline: discipline, value: 8)
    exam.tap(&:save!)
  end

  def update_exam(saved)
    allow_any_instance_of(ConceptualExam).to receive(:save).and_return(saved)
    allow(controller).to receive(:authorize_classroom_reach)
    allow(controller).to receive(:set_options_by_user)
    allow(controller).to receive(:fetch_collections)
    allow(controller).to receive(:respond_to_save) { controller.redirect_to(conceptual_exams_path) }
    allow(controller).to receive(:can_change_school_year?).and_return(true)
    put :update, params: {
      locale: 'pt-BR', id: conceptual_exam.id,
      conceptual_exam: {
        unity_id: conceptual_exam.unity_id, classroom_id: conceptual_exam.classroom_id,
        student_id: conceptual_exam.student_id, step_id: conceptual_exam.step_id,
        recorded_at: conceptual_exam.recorded_at
      }
    }
  end

  it 'tracks the saved concepts with the step' do
    update_exam(true)

    expect_tracked(
      'notas_lancadas',
      tipo: 'conceitual', acao: 'atualizado', turma_id: classroom.id, etapa: conceptual_exam.step_number
    )
  end

  it 'does not track concepts that were not saved' do
    update_exam(false)

    expect_not_tracked('notas_lancadas')
  end
end

RSpec.describe DashboardController, type: :controller do
  include_context 'with a teacher tracked by product analytics'

  before { allow(ProductAnalytics).to receive(:configured?).and_return(true) }

  it 'tracks the opening of the home page' do
    get :index, params: { locale: 'pt-BR' }

    expect(response).to have_http_status(:ok)
    expect(ProductAnalytics).to have_received(:track).with('home_acessada')
    expect_not_tracked('modulo_acessado')
  end
end

RSpec.describe LessonsBoardsController, type: :controller do
  include_context 'with a teacher tracked by product analytics'

  let(:product_analytics_configured) { true }

  before { allow(ProductAnalytics).to receive(:configured?).and_return(product_analytics_configured) }

  it 'tracks the opening of the entry screen of a menu item' do
    get :index, params: { locale: 'pt-BR' }

    expect(response).to have_http_status(:ok)
    expect(ProductAnalytics).to have_received(:track).with(
      'modulo_acessado', modulo: 'lessons_boards', tela: 'lessons_boards', acao_tela: 'index'
    )
  end

  it 'does not track an XHR request to the same screen' do
    get :index, params: { locale: 'pt-BR' }, xhr: true

    expect_not_tracked('modulo_acessado')
  end

  # Com Accept de página, só a checagem de XHR separa esta requisição da abertura da tela
  it 'does not track an XHR request that asks for HTML' do
    request.headers['Accept'] = 'text/html'

    get :index, params: { locale: 'pt-BR' }, xhr: true

    expect(response).to have_http_status(:ok)
    expect_not_tracked('modulo_acessado')
  end

  it 'does not track a screen that is not the entry of a menu item' do
    get :new, params: { locale: 'pt-BR' }

    expect_not_tracked('modulo_acessado')
  end

  # O registro roda depois de a página ter sido montada: a falha dele não pode trocar a tela por erro
  it 'opens the screen and reports the failure when the tracking of the navigation fails' do
    allow(ProductAnalytics::MenuMap).to receive(:module_for).and_raise('mapa do menu quebrado')
    allow(Honeybadger).to receive(:notify)

    get :index, params: { locale: 'pt-BR' }

    expect(response).to have_http_status(:ok)
    expect(Honeybadger).to have_received(:notify).with(
      an_instance_of(RuntimeError), context: { product_analytics_event: 'navegacao' }
    )
  end

  # O envio de verdade, sem o disparo simulado: o código decide que a abertura de módulo não vai ao
  # PostHog, sem depender de posthog_disabled_events.
  context 'when the event goes through the real enqueue' do
    let(:secrets) { Rails.application.secrets }
    let(:metrics_api_key) { nil }

    before do
      Sidekiq::Worker.clear_all
      allow(ProductAnalytics).to receive(:configured?).and_call_original
      allow(ProductAnalytics).to receive(:track).and_call_original
      allow(secrets).to receive_messages(
        posthog_api_key: 'phc_test', posthog_host: 'https://posthog.example.com',
        posthog_identity_secret: 'identity-secret', posthog_enabled: 'true', posthog_disabled_events: nil,
        metrics_api_key: metrics_api_key, metrics_host: 'https://metrics.example.com', metrics_enabled: 'true',
        metrics_disabled_events: nil
      )
    end

    it 'enqueues no job for the opening of a menu item when only PostHog is configured' do
      get :index, params: { locale: 'pt-BR' }

      expect(response).to have_http_status(:ok)
      expect(ProductAnalyticsWorker.jobs).to be_empty
    end

    context 'with Metrics configured' do
      let(:metrics_api_key) { 'metrics_test' }

      it 'enqueues the opening of a menu item only to Metrics' do
        get :index, params: { locale: 'pt-BR' }

        expect(ProductAnalyticsWorker.jobs.map { |job| [job['args'].first['event'], job['args'].second] })
          .to eq([%w[modulo_acessado metrics]])
      end
    end
  end

  context 'when product analytics is not configured' do
    let(:product_analytics_configured) { false }

    it 'does not even resolve the menu' do
      expect(ProductAnalytics::MenuMap).not_to receive(:module_for)

      get :index, params: { locale: 'pt-BR' }

      expect_not_tracked('modulo_acessado')
    end
  end
end

# Sem stub em ProductAnalytics: o evento de navegação precisa enxergar o usuário da requisição, que só
# existe dentro dos around_action do ApplicationController.
RSpec.describe DashboardController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_teacher, admin: false) }
  let(:secrets) { Rails.application.secrets }

  around do |example|
    entity.using_connection { example.run }
  end

  before do
    Sidekiq::Worker.clear_all
    allow(secrets).to receive(:posthog_api_key).and_return('phc_test')
    allow(secrets).to receive(:posthog_host).and_return('https://posthog.example.com')
    allow(secrets).to receive(:posthog_identity_secret).and_return('identity-secret')
    allow(secrets).to receive(:posthog_disabled_events).and_return(nil)
    allow(secrets).to receive(:posthog_enabled).and_return(true)
    allow(secrets).to receive(:posthog_environment).and_return(nil)
    sign_in(user)
    request.env['REQUEST_PATH'] = ''
  end

  it 'enqueues the home event with the context of the request' do
    get :index, params: { locale: 'pt-BR' }

    events = ProductAnalyticsWorker.jobs.map { |job| job['args'].first }

    expect(events.map { |event| event['event'] }).to eq(['home_acessada'])
    expect(events.first['properties']).to include(
      'entidade_id' => entity.id, 'perfil_acesso' => AccessLevel::TEACHER, 'origem' => 'web'
    )
  end
end

# Cada resposta abaixo difere da abertura de tela em uma única condição: o formato ou o status.
RSpec.describe ApplicationController, 'page access', type: :controller do
  controller do
    def index
      render plain: 'tela'
    end

    def show
      render json: {}
    end

    def new
      render plain: 'tela', status: :accepted
    end
  end

  include_context 'with a teacher tracked by product analytics'

  before do
    allow(ProductAnalytics).to receive(:configured?).and_return(true)
    allow(ProductAnalytics::MenuMap).to receive(:module_for).and_return('menu_de_teste')
  end

  it 'tracks a full page answered with success' do
    get :index, params: { locale: 'pt-BR' }

    expect(response).to have_http_status(:ok)
    expect_tracked('modulo_acessado', modulo: 'menu_de_teste')
  end

  it 'does not track an answer that is not HTML' do
    get :show, params: { locale: 'pt-BR', id: 1, format: :json }

    expect(response).to have_http_status(:ok)
    expect_not_tracked('modulo_acessado')
  end

  it 'does not track an answer with a status other than 200' do
    get :new, params: { locale: 'pt-BR' }

    expect(response).to have_http_status(:accepted)
    expect_not_tracked('modulo_acessado')
  end
end

RSpec.describe ApplicationController, type: :controller do
  controller do
    def index
      send_pdf('relatorio_de_teste', '%PDF')
    end
  end

  include_context 'with a teacher tracked by product analytics'

  it 'tracks every report generated through send_pdf' do
    allow(File).to receive(:open)

    get :index, params: { locale: 'pt-BR' }

    expect(ProductAnalytics).to have_received(:track).with(
      'relatorio_emitido', relatorio: 'relatorio_de_teste', tela: 'anonymous'
    )
  end
end

# O cadastro entra pelo sign_in direto do Devise, que não chama o callback de autenticação
RSpec.describe RegistrationsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around do |example|
    entity.using_connection { example.run }
  end

  before do
    allow(ProductAnalytics).to receive(:track)
    allow(RegistrationTeacherLinkerService).to receive(:call)
  end

  def sign_up(user)
    allow_any_instance_of(Signup).to receive(:save).and_return(user)
    post :create, params: { locale: 'pt-BR', signup: { first_name: 'Nome', password: 'Senha@2026' } }
  end

  it 'tracks the login of an active user signed in by the sign up' do
    user = create(:user, status: UserStatus::ACTIVE)

    sign_up(user)

    expect(controller.current_user).to eq(user)
    expect(ProductAnalytics).to have_received(:track).with(
      'login_realizado', user: user, entity: entity, metodo: 'cadastro'
    )
  end

  it 'does not track a sign up that waits for approval' do
    sign_up(create(:user, status: UserStatus::PENDING))

    expect(ProductAnalytics).not_to have_received(:track).with('login_realizado', any_args)
  end
end
