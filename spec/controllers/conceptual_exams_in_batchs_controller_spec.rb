require 'rails_helper'

RSpec.describe ConceptualExamsInBatchsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  let(:user_role) { user.user_roles.first }
  let(:unity) { user_role.unity }
  let(:current_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:school_calendar) { create(:school_calendar, unity: unity) }
  let(:classroom) do
    create(:classroom, :with_classroom_trimester_steps, unity: unity, school_calendar: school_calendar)
  end

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_user_classroom).and_return(classroom)
    allow(controller).to receive(:current_user_discipline).and_return(discipline)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
    allow(controller).to receive(:current_unity).and_return(unity)
    allow(controller).to receive(:adjusted_period)
    allow(controller).to receive(:require_specific_teacher)
    allow(controller).to receive(:conceptual_exams_status).and_return({})
    request.env['REQUEST_PATH'] = ''
  end

  describe 'GET #index' do
    context 'when the filter is a scalar value' do
      it 'renders the list without filter' do
        get :index, params: { locale: 'pt-BR', filter: 'abc' }

        expect(response).to have_http_status(:ok)
        expect(assigns(:conceptual_exams)).to be_a(ActiveRecord::Relation)
      end
    end

    context 'when checking the teacher link with the classroom' do
      before do
        allow(controller).to receive(:require_specific_teacher).and_call_original
      end

      it 'redirects with an alert when the teacher has no link with the classroom' do
        get :index, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_specific_teacher'))
      end

      it 'redirects with an alert when the link does not allow absence by discipline' do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          teacher: current_teacher,
          discipline: discipline,
          allow_absence_by_discipline: 0
        )

        get :index, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_specific_teacher'))
      end

      it 'redirects with an alert when the link has no absence by discipline value' do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          teacher: current_teacher,
          discipline: discipline,
          allow_absence_by_discipline: nil
        )

        get :index, params: { locale: 'pt-BR' }

        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq(I18n.t('errors.general.require_specific_teacher'))
      end

      it 'renders the list when the link allows absence by discipline' do
        create(
          :teacher_discipline_classroom,
          classroom: classroom,
          teacher: current_teacher,
          discipline: discipline,
          allow_absence_by_discipline: 1
        )

        get :index, params: { locale: 'pt-BR' }

        expect(response).to have_http_status(:ok)
        expect(flash[:alert]).to be_nil
      end
    end
  end
end
