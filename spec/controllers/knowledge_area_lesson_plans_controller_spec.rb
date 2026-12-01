require 'rails_helper'

RSpec.describe KnowledgeAreaLessonPlansController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:current_teacher) { create(:teacher) }
  let(:user) { create(:user_with_user_role, admin: false, teacher_id: current_teacher.id) }
  let(:knowledge_area_lesson_plan) do
    create(:knowledge_area_lesson_plan, :with_teacher_discipline_classroom, teacher: current_teacher)
  end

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
    before do
      allow(KnowledgeAreaLessonPlanPdfData).to receive(:call).and_return(pages: [], logo_src: nil)
    end

    it 'publishes the generated pdf in its own url' do
      allow(ReportGenerator).to receive(:call).and_return(double(body: '%PDF-1.4 fake'))

      get :print, params: { locale: 'pt-BR', id: knowledge_area_lesson_plan.id }

      expect(KnowledgeAreaLessonPlanPdfData).to have_received(:call).with(
        hash_including(knowledge_area_lesson_plan: knowledge_area_lesson_plan, teacher: current_teacher)
      )
      expect(ReportGenerator).to have_received(:call).with(anything, driver: :pluto, as: :json)
      expect(response).to have_http_status(:found)
      expect(response.location).to match(%r{/relatorios/planos-de-aula-por-areas-de-conhecimento-\h+\.pdf\z})

      pdf_path = Rails.root.join('public', response.location.sub(%r{\Ahttps?://[^/]+/}, ''))
      expect(File.read(pdf_path)).to eq('%PDF-1.4 fake')
      File.delete(pdf_path)
    end

    it 'goes back to the list and notifies when the report service fails' do
      allow(ReportGenerator).to receive(:call).and_raise(RestClient::Exceptions::OpenTimeout)
      allow(Honeybadger).to receive(:notify)

      get :print, params: { locale: 'pt-BR', id: knowledge_area_lesson_plan.id }

      expect(Honeybadger).to have_received(:notify).with(
        kind_of(RestClient::Exceptions::OpenTimeout),
        context: hash_including(knowledge_area_lesson_plan_id: knowledge_area_lesson_plan.id)
      )
      expect(response).to redirect_to(knowledge_area_lesson_plans_path)
      expect(flash[:alert]).to eq(I18n.t('errors.general.report_generation_failed'))
    end
  end
end
