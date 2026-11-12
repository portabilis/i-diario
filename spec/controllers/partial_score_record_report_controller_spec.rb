require 'rails_helper'

RSpec.describe PartialScoreRecordReportController, type: :controller do
  render_views

  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_trimester_steps, unity: unity) }
  let(:user) do
    create(
      :user,
      :with_user_role_administrator,
      current_unity_id: unity.id,
      current_school_year: school_calendar.year,
      current_classroom_id: nil
    )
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
    allow(Honeybadger).to receive(:notify)

    sign_in(user)
    allow(controller).to receive(:current_school_calendar).and_return(school_calendar)
    allow(controller).to receive(:current_unity).and_return(unity)
  end

  describe 'GET #form' do
    context 'when the profile has no classroom selected' do
      it 'renders the form with an empty students list' do
        get :form, params: { locale: 'pt-BR' }

        expect(response).to have_http_status(:ok)
        expect(assigns(:partial_score_record_report_form).classroom_id).to be_nil
        expect(controller.send(:students)).to be_empty
      end
    end
  end

  describe 'POST #report' do
    context 'when the form is submitted without a classroom' do
      it 'renders the form with the classroom error instead of raising' do
        post :report, params: {
          partial_score_record_report_form: { unity_id: unity.id },
          locale: 'pt-BR'
        }

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:form)
        expect(assigns(:partial_score_record_report_form).errors[:classroom_id]).to be_present
      end
    end
  end
end
