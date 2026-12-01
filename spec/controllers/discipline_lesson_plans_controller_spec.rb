require 'rails_helper'

RSpec.describe DisciplineLessonPlansController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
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
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, opened_year: true) }
  let(:current_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) {
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      :with_classroom_trimester_steps,
      :score_type_numeric,
      unity: unity,
      teacher: current_teacher,
      discipline: discipline,
      school_calendar: school_calendar
    )
  }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
    request.env['REQUEST_PATH'] = ''
  end

  describe 'GET #print' do
    let(:discipline_lesson_plan) do
      create(
        :discipline_lesson_plan,
        discipline: discipline,
        teacher_id: current_teacher.id,
        lesson_plan: create(:lesson_plan, classroom: classroom, teacher_id: current_teacher.id)
      )
    end

    before do
      allow(DisciplineLessonPlanPdfData).to receive(:call).and_return(pages: [], logo_src: nil)
    end

    it 'publishes the generated pdf in its own url' do
      allow(ReportGenerator).to receive(:call).and_return(double(body: '%PDF-1.4 fake'))

      get :print, params: { locale: 'pt-BR', id: discipline_lesson_plan.id }

      expect(DisciplineLessonPlanPdfData).to have_received(:call).with(
        hash_including(discipline_lesson_plan: discipline_lesson_plan, teacher: current_teacher)
      )
      expect(ReportGenerator).to have_received(:call).with(anything, driver: :pluto, as: :json)
      expect(response).to have_http_status(:found)
      expect(response.location).to match(%r{/relatorios/planos-de-aula-por-disciplina-\h+\.pdf\z})

      pdf_path = Rails.root.join('public', response.location.sub(%r{\Ahttps?://[^/]+/}, ''))
      expect(File.read(pdf_path)).to eq('%PDF-1.4 fake')
      File.delete(pdf_path)
    end

    it 'goes back to the list and notifies when the report service fails' do
      allow(ReportGenerator).to receive(:call).and_raise(RestClient::Exceptions::OpenTimeout)
      allow(Honeybadger).to receive(:notify)

      get :print, params: { locale: 'pt-BR', id: discipline_lesson_plan.id }

      expect(Honeybadger).to have_received(:notify).with(
        kind_of(RestClient::Exceptions::OpenTimeout),
        context: hash_including(discipline_lesson_plan_id: discipline_lesson_plan.id)
      )
      expect(response).to redirect_to(discipline_lesson_plans_path)
      expect(flash[:alert]).to eq(I18n.t('errors.general.report_generation_failed'))
    end
  end

  describe 'GET #index' do
    context 'when the filter is a scalar value' do
      before do
        get :index, params: { locale: 'pt-BR', filter: 'abc' }
      end

      it 'renders the list without filter' do
        expect(response).to have_http_status(:ok)
        expect(assigns(:discipline_lesson_plans)).to be_a(ActiveRecord::Relation)
      end
    end

    context 'when the profile has no unity' do
      before do
        allow(controller).to receive(:current_unity).and_return(nil)

        get :index, params: { locale: 'pt-BR' }
      end

      it 'redirects to the root path asking for a unity' do
        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
      end
    end
  end

  describe 'GET #show' do
    let(:discipline_lesson_plan) { create(:discipline_lesson_plan, :with_teacher_discipline_classroom) }

    context 'when the profile has unity' do
      before do
        get :show, params: { locale: 'pt-BR', id: discipline_lesson_plan.id }
      end

      it 'renders the lesson plan' do
        expect(response).to have_http_status(:ok)
      end
    end

    context 'when the profile has no unity' do
      before do
        allow(controller).to receive(:current_unity).and_return(nil)

        get :show, params: { locale: 'pt-BR', id: discipline_lesson_plan.id }
      end

      it 'redirects to the root path asking for a unity' do
        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
      end
    end
  end
end
