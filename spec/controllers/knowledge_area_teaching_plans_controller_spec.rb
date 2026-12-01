require 'rails_helper'

RSpec.describe KnowledgeAreaTeachingPlansController, type: :controller do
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
  let(:knowledge_area) { create(:knowledge_area) }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    knowledge_area.disciplines << discipline
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
    request.env['REQUEST_PATH'] = ''
  end

  describe 'GET #index' do
    context 'when the filter is a scalar value' do
      before do
        get :index, params: { locale: 'pt-BR', filter: 'abc' }
      end

      it 'renders the list without filter' do
        expect(response).to have_http_status(:ok)
        expect(assigns(:knowledge_area_teaching_plans)).to be_a(ActiveRecord::Relation)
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
    let(:knowledge_area_teaching_plan) do
      create(
        :knowledge_area_teaching_plan,
        :with_teacher_discipline_classroom,
        teacher: current_teacher,
        classroom: classroom,
        discipline: discipline,
        knowledge_area_ids: knowledge_area.id.to_s
      )
    end

    before do
      # O before_action yearly_term_type_id roda antes do guard e busca a etapa 'Anual' pela descrição.
      SchoolTermType.find_by(description: 'Anual') || create(:school_term_type, description: 'Anual')
    end

    context 'when the profile has unity' do
      before do
        get :show, params: { locale: 'pt-BR', id: knowledge_area_teaching_plan.id }
      end

      it 'renders the plan' do
        expect(response).to have_http_status(:ok)
      end
    end

    context 'when the profile has no unity' do
      before do
        allow(controller).to receive(:current_unity).and_return(nil)

        get :show, params: { locale: 'pt-BR', id: knowledge_area_teaching_plan.id }
      end

      it 'redirects to the root path asking for a unity' do
        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
      end
    end
  end
end
