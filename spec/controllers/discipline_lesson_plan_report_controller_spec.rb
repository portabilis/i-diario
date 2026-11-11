require 'rails_helper'

RSpec.describe DisciplineLessonPlanReportController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, opened_year: true) }
  let(:current_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) {
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      :with_classroom_trimester_steps,
      unity: unity,
      teacher: current_teacher,
      discipline: discipline,
      school_calendar: school_calendar
    )
  }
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
  let(:user_role) { user.user_roles.first }

  let(:params) {
    {
      locale: 'pt-BR',
      discipline_lesson_plan_report_form: {
        unity_id: unity.id,
        classroom_id: classroom.id,
        discipline_id: discipline.id,
        date_start: '01/02/2017',
        date_end: '28/02/2017',
        author: PlansAuthors::MY_PLANS
      }
    }
  }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    user_role.unity = unity
    user_role.save!
    user.current_user_role = user_role
    user.save!

    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_unity).and_return(unity)
    allow(controller).to receive(:current_school_calendar).and_return(school_calendar)
  end

  describe 'POST #content_record_report' do
    context 'when the form is valid' do
      before do
        allow_any_instance_of(DisciplineLessonPlanReportForm).to receive(:valid?).and_return(true)
        allow(DisciplineContentRecordReportData).to receive(:call).and_return(pages: [], logo_src: nil)
      end

      it 'publishes the generated pdf in its own url' do
        allow(ReportGenerator).to receive(:call).and_return(double(body: '%PDF-1.4 fake'))

        post :content_record_report, params: params

        expect(DisciplineContentRecordReportData).to have_received(:call).with(
          hash_including(date_start: '01/02/2017', date_end: '28/02/2017', teacher: current_teacher)
        )
        expect(ReportGenerator).to have_received(:call).with(anything, driver: :pluto, as: :json)
        # O arquivo precisa ficar acessível por GET: o navegador refaz a requisição ao salvar.
        expect(response).to have_http_status(:found)
        expect(response.location).to match(%r{/relatorios/registros-de-conteudos-por-disciplina-\h+\.pdf\z})

        pdf_path = Rails.root.join('public', response.location.sub(%r{\Ahttps?://[^/]+/}, ''))
        expect(File.read(pdf_path)).to eq('%PDF-1.4 fake')
        File.delete(pdf_path)
      end

      it 'renders the form again and notifies when the report service fails' do
        allow(ReportGenerator).to receive(:call).and_raise(RestClient::Exceptions::OpenTimeout)
        allow(Honeybadger).to receive(:notify)

        post :content_record_report, params: params

        expect(Honeybadger).to have_received(:notify).with(
          kind_of(RestClient::Exceptions::OpenTimeout),
          context: hash_including('classroom_id' => classroom.id.to_s, 'date_start' => '01/02/2017')
        )
        expect(response).to render_template(:form)
        expect(flash[:alert]).to eq(I18n.t('errors.general.report_generation_failed'))
      end
    end

    context 'when the form is invalid' do
      it 'renders the form without building the report' do
        allow(DisciplineContentRecordReportData).to receive(:call)
        allow(ReportGenerator).to receive(:call)

        post :content_record_report, params: params.deep_merge(discipline_lesson_plan_report_form: { date_start: '' })

        expect(DisciplineContentRecordReportData).to_not have_received(:call)
        expect(ReportGenerator).to_not have_received(:call)
        expect(response).to render_template(:form)
      end
    end
  end
end
