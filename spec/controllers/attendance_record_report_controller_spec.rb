# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AttendanceRecordReportController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, opened_year: true) }
  let(:current_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:grade) { create(:grade) }
  let(:classroom) {
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      :with_classroom_trimester_steps,
      unity: unity,
      teacher: current_teacher,
      grade: grade,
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
      attendance_record_report_form: {
        unity_id: unity.id,
        classroom_id: classroom.id,
        discipline_id: discipline.id,
        period: classroom.period,
        class_numbers: '1',
        start_at: '01/02/2017',
        end_at: '28/02/2017',
        school_calendar_year: classroom.year,
        current_teacher_id: current_teacher.id,
        second_teacher_signature: 'false'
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
    allow(controller).to receive(:current_classroom).and_return(classroom)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_unity).and_return(unity)
    allow(controller).to receive(:current_school_calendar).and_return(school_calendar)
  end

  describe 'GET #form' do
    before do
      allow(controller).to receive(:current_user_classroom).and_return(classroom)
      allow(controller).to receive(:current_unity).and_return(nil)
      request.env['REQUEST_PATH'] = ''
    end

    it 'redirects to the root path asking for a unity' do
      get :form, params: { locale: 'pt-BR' }

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
    end
  end

  describe 'POST #report' do
    context 'when the form is valid' do
      before do
        allow_any_instance_of(AttendanceRecordReportForm).to receive(:valid?).and_return(true)
        allow(AttendanceRecordReportData).to receive(:call).and_return(
          header: {}, show_percentage: false, second_teacher_signature: false,
          any_student_with_dependence: false, columns_count: 44, classes_given: 0, pages: []
        )
      end

      it 'publishes the generated pdf in its own url' do
        allow(ReportGenerator).to receive(:call).and_return(double(body: '%PDF-1.4 fake'))

        post :report, params: params

        expect(ReportGenerator).to have_received(:call).with(anything, driver: :pluto, as: :json)
        # O arquivo precisa ficar acessível por GET: o navegador refaz a requisição ao salvar.
        expect(response).to have_http_status(:found)
        expect(response.location).to match(%r{/relatorios/registro-de-frequencia-\h+\.pdf\z})

        pdf_path = Rails.root.join('public', response.location.sub(%r{\Ahttps?://[^/]+/}, ''))
        expect(File.read(pdf_path)).to eq('%PDF-1.4 fake')
        File.delete(pdf_path)
      end

      it 'renders the form again and notifies when the report service fails' do
        allow(ReportGenerator).to receive(:call).and_raise(RestClient::Exceptions::OpenTimeout)
        allow(Honeybadger).to receive(:notify)

        post :report, params: params

        expect(Honeybadger).to have_received(:notify)
        expect(response).to render_template(:form)
        expect(flash[:alert]).to eq(I18n.t('errors.general.report_generation_failed'))
      end
    end

    context 'when the form is invalid' do
      it 'renders the form without calling the report service' do
        allow(ReportGenerator).to receive(:call)

        post :report, params: params.deep_merge(attendance_record_report_form: { start_at: '' })

        expect(ReportGenerator).to_not have_received(:call)
        expect(response).to render_template(:form)
      end
    end
  end
end
