require 'rails_helper'

RSpec.describe ExamRecordReportController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  let(:unity) { create(:unity) }
  let(:teacher) { create(:teacher) }
  let(:other_teacher) { create(:teacher) }
  let(:teacher_discipline) { create(:discipline, description: 'Matemática') }
  let(:other_discipline) { create(:discipline, description: 'Arte') }
  let(:school_calendar) { create(:school_calendar, :with_trimester_steps, unity: unity) }

  let(:classroom) do
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      teacher: teacher,
      discipline: teacher_discipline,
      school_calendar: school_calendar,
      year: school_calendar.year,
      unity: unity
    )
  end

  let(:other_classroom) do
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      teacher: other_teacher,
      discipline: other_discipline,
      school_calendar: school_calendar,
      year: school_calendar.year,
      unity: unity
    )
  end

  let(:admin_user) do
    create(
      :user,
      :with_user_role_administrator,
      assumed_teacher_id: teacher.id,
      current_unity_id: unity.id,
      current_school_year: classroom.year,
      current_classroom_id: classroom.id,
      current_discipline_id: teacher_discipline.id
    )
  end

  before do
    create(
      :teacher_discipline_classroom,
      classroom: classroom,
      discipline: other_discipline,
      teacher: other_teacher,
      year: classroom.year
    )

    sign_in(admin_user)
    allow(controller).to receive(:current_school_year).and_return(classroom.year)
  end

  def response_ids(key)
    JSON.parse(response.body)[key].map { |element| element['id'] }
  end

  describe 'GET #form' do
    it 'redirects to the root path asking for a unity' do
      allow(controller).to receive(:current_unity).and_return(nil)

      get :form, params: { locale: 'pt-BR' }

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(I18n.t('errors.general.require_current_unity'))
    end

    it 'lists only the unities where the profile teacher has classrooms' do
      create(
        :classroom,
        :with_teacher_discipline_classroom,
        teacher: other_teacher,
        discipline: other_discipline,
        unity: create(:unity)
      )

      get :form, params: { locale: 'pt-BR' }

      expect(response).to have_http_status(:ok)
      expect(assigns(:unities)).to eq([unity])
    end

    context 'when the user is not an administrator' do
      let(:employee_user) do
        create(
          :user,
          :with_user_role_administrator,
          admin: false,
          assumed_teacher_id: teacher.id,
          current_unity_id: unity.id,
          current_school_year: classroom.year,
          current_classroom_id: classroom.id,
          current_discipline_id: teacher_discipline.id
        )
      end

      it 'lists the unity of the profile, which is the only one the user can use' do
        create(
          :classroom,
          :with_teacher_discipline_classroom,
          teacher: teacher,
          discipline: teacher_discipline,
          unity: create(:unity)
        )
        sign_in(employee_user)

        get :form, params: { locale: 'pt-BR' }

        expect(assigns(:unities)).to eq([unity])
      end
    end
  end

  describe 'GET #classrooms' do
    it 'returns only the classrooms of the profile teacher in the unity' do
      other_classroom

      get :classrooms, params: { locale: 'pt-BR', format: 'json', unity_id: unity.id }

      expect(response).to have_http_status(:ok)
      expect(response_ids('classrooms')).to eq([classroom.id])
    end

    it 'returns an empty list when the unity is blank' do
      get :classrooms, params: { locale: 'pt-BR', format: 'json', unity_id: '' }

      expect(response_ids('classrooms')).to eq([])
    end
  end

  describe 'GET #disciplines' do
    it 'returns only the disciplines the profile teacher teaches in the classroom' do
      get :disciplines, params: { locale: 'pt-BR', format: 'json', classroom_id: classroom.id }

      expect(response).to have_http_status(:ok)
      expect(response_ids('disciplines')).to eq([teacher_discipline.id])
    end

    it 'returns the disciplines ordered by description' do
      second_discipline = create(:discipline, description: 'Ciências')
      create(
        :teacher_discipline_classroom,
        classroom: classroom,
        discipline: second_discipline,
        teacher: teacher,
        year: classroom.year
      )

      get :disciplines, params: { locale: 'pt-BR', format: 'json', classroom_id: classroom.id }

      expect(response_ids('disciplines')).to eq([second_discipline.id, teacher_discipline.id])
    end

    it 'returns an empty list when the classroom is blank' do
      get :disciplines, params: { locale: 'pt-BR', format: 'json', classroom_id: '' }

      expect(response_ids('disciplines')).to eq([])
    end

    context 'when the user has the teacher role' do
      let(:teacher_user) do
        create(
          :user,
          :with_user_role_teacher,
          teacher_id: teacher.id,
          current_unity_id: unity.id,
          current_school_year: classroom.year,
          current_classroom_id: classroom.id,
          current_discipline_id: teacher_discipline.id
        )
      end

      before { sign_in(teacher_user) }

      it 'returns only the disciplines the teacher teaches in the classroom' do
        get :disciplines, params: { locale: 'pt-BR', format: 'json', classroom_id: classroom.id }

        expect(response_ids('disciplines')).to eq([teacher_discipline.id])
      end
    end
  end

  describe 'POST #report' do
    let(:report_data) do
      { header: {}, show_recovery_lowest_note: false, legend: '', any_student_with_dependence: false, pages: [] }
    end

    def post_report(discipline)
      post :report, params: {
        locale: 'pt-BR',
        exam_record_report_form: {
          unity_id: unity.id,
          classroom_id: classroom.id,
          discipline_id: discipline.id,
          school_calendar_step_id: school_calendar.steps.first.id
        }
      }
    end

    it 'rejects a discipline the profile teacher does not teach in the classroom' do
      post_report(other_discipline)

      expect(response).to render_template(:form)
      expect(assigns(:exam_record_report_form).errors[:discipline_id]).to(
        include('não é lecionada pelo professor do perfil nesta turma')
      )
    end

    it 'accepts a discipline the profile teacher teaches in the classroom' do
      post_report(teacher_discipline)

      expect(assigns(:exam_record_report_form).errors[:discipline_id]).to be_empty
    end

    it 'renders the form without calling the report service when the form is invalid' do
      allow(ReportGenerator).to receive(:call)

      post_report(other_discipline)

      expect(ReportGenerator).not_to have_received(:call)
      expect(response).to render_template(:form)
    end

    context 'when the form is valid' do
      before do
        allow_any_instance_of(ExamRecordReportForm).to receive(:valid?).and_return(true)
        allow(ExamRecordReportData).to receive(:call).and_return(report_data)
      end

      it 'publishes the generated pdf in its own url' do
        allow(ReportGenerator).to receive(:call).and_return(double(body: '%PDF-1.4 fake'))

        post_report(teacher_discipline)

        expect(ReportGenerator).to have_received(:call).with(anything, driver: :pluto, as: :json)
        # O arquivo precisa ficar acessível por GET: o navegador refaz a requisição ao salvar.
        expect(response).to have_http_status(:found)
        expect(response.location).to match(%r{/relatorios/registro-de-avaliacao-numerica-\h+\.pdf\z})

        pdf_path = Rails.root.join('public', response.location.sub(%r{\Ahttps?://[^/]+/}, ''))
        expect(File.read(pdf_path)).to eq('%PDF-1.4 fake')
        File.delete(pdf_path)
      end

      it 'renders the form again and notifies when the report service fails' do
        allow(ReportGenerator).to receive(:call).and_raise(RestClient::Exceptions::OpenTimeout)
        allow(Honeybadger).to receive(:notify)

        post_report(teacher_discipline)

        expect(Honeybadger).to have_received(:notify)
        expect(response).to render_template(:form)
        expect(flash[:alert]).to eq(I18n.t('errors.general.report_generation_failed'))
      end
    end

    context 'when the classroom chosen in the form is not the profile classroom' do
      let(:chosen_classroom) do
        create(:classroom, :with_teacher_discipline_classroom, teacher: teacher, discipline: teacher_discipline,
                                                               school_calendar: school_calendar, unity: unity,
                                                               year: school_calendar.year)
      end
      let(:step) { school_calendar.steps.first }

      before do
        allow_any_instance_of(ExamRecordReportForm).to receive(:valid?).and_return(true)
        allow(ExamRecordReportData).to receive(:call).and_return(report_data)
        allow(ReportGenerator).to receive(:call).and_return(double(body: '%PDF-1.4 fake'))
        allow(controller).to receive(:send_pdf) { controller.head(:ok) }
        allow(TestSettingFetcher).to receive(:current).and_call_original
      end

      it 'fetches the test setting of the chosen classroom' do
        post :report, params: {
          locale: 'pt-BR',
          exam_record_report_form: { unity_id: unity.id, classroom_id: chosen_classroom.id,
                                     discipline_id: teacher_discipline.id, school_calendar_step_id: step.id }
        }

        expect(TestSettingFetcher).to have_received(:current).with(chosen_classroom, step)
        expect(TestSettingFetcher).not_to have_received(:current).with(classroom, anything)
      end
    end

    context 'when the unity or the classroom is blank' do
      render_views

      # O layout referencia os pacotes do webpack, que não são compilados no ambiente de teste.
      # Sem isso a renderização estoura, o tratamento genérico de erro assume e a requisição
      # redireciona antes de o formulário chegar à resposta.
      before do
        allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
        allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
      end

      def post_blank_report(form_params)
        post :report, params: { locale: 'pt-BR', exam_record_report_form: form_params }
      end

      it 'renders the form with validation errors when the classroom is blank' do
        post_blank_report(unity_id: unity.id, classroom_id: '', discipline_id: '', school_calendar_step_id: '')

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:form)
        expect(response.body).to include('não pode ficar em branco')
        expect(assigns(:exam_record_report_form).errors).to include(:classroom_id, :discipline_id)
        expect(assigns(:school_calendar_steps)).to match_array(school_calendar.steps)
      end

      it 'renders the form with validation errors when the unity and the classroom are blank' do
        post_blank_report(unity_id: '', classroom_id: '', discipline_id: '', school_calendar_step_id: '')

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:form)
        expect(response.body).to include('não pode ficar em branco')
        expect(assigns(:exam_record_report_form).errors).to include(:unity_id, :classroom_id)
        expect(assigns(:school_calendar_steps)).to be_empty
      end
    end

    context 'when the step does not follow the calendar of the chosen classroom' do
      let(:classroom_with_own_calendar) do
        create(
          :classroom,
          :with_teacher_discipline_classroom,
          :with_classroom_trimester_steps,
          teacher: teacher,
          discipline: teacher_discipline,
          school_calendar: school_calendar,
          year: school_calendar.year,
          unity: unity
        )
      end

      let(:classroom_step) { classroom_with_own_calendar.calendar.classroom_steps.first }
      let(:school_step) { school_calendar.steps.first }
      let(:error_message) { 'não pertence ao calendário da turma selecionada' }

      # A nota no período da etapa mostra que a recusa vem da etapa, e não da falta de notas
      def create_daily_note(classroom, step)
        test_date = (step.start_at.to_date..step.end_at.to_date).find { |date| !date.saturday? && !date.sunday? }
        avaliation = create(
          :avaliation, :with_teacher_discipline_classroom,
          classroom: classroom, discipline: teacher_discipline, school_calendar: school_calendar,
          teacher: teacher, test_date: test_date
        )

        create(:daily_note, avaliation: avaliation)
      end

      def post_step_report(classroom, step_params)
        post :report, params: {
          locale: 'pt-BR',
          exam_record_report_form: {
            unity_id: unity.id,
            classroom_id: classroom.id,
            discipline_id: teacher_discipline.id
          }.merge(step_params)
        }
      end

      def form_errors(attribute)
        assigns(:exam_record_report_form).errors[attribute]
      end

      before do
        allow(ReportGenerator).to receive(:call).and_return(double(body: '%PDF-1.4 fake'))
      end

      it 'rejects a classroom step for a classroom that follows the school steps' do
        create_daily_note(classroom, classroom_step)

        post_step_report(classroom, school_calendar_classroom_step_id: classroom_step.id)

        expect(response).to render_template(:form)
        expect(form_errors(:school_calendar_step_id)).to include(error_message)
      end

      it 'rejects a school step for a classroom with its own calendar' do
        create_daily_note(classroom_with_own_calendar, school_step)

        post_step_report(classroom_with_own_calendar, school_calendar_step_id: school_step.id)

        expect(response).to render_template(:form)
        expect(form_errors(:school_calendar_classroom_step_id)).to include(error_message)
      end

      it 'rejects a school step id that does not exist for a classroom with its own calendar' do
        post_step_report(classroom_with_own_calendar, school_calendar_step_id: SchoolCalendarStep.maximum(:id).to_i + 1)

        expect(response).to render_template(:form)
        expect(form_errors(:school_calendar_classroom_step_id)).to include(error_message)
      end

      it 'rejects a classroom step of another classroom' do
        another_classroom = create(
          :classroom,
          :with_classroom_trimester_steps,
          school_calendar: school_calendar,
          year: school_calendar.year,
          unity: unity
        )
        another_classroom_step = another_classroom.calendar.classroom_steps.first

        post_step_report(classroom_with_own_calendar, school_calendar_classroom_step_id: another_classroom_step.id)

        expect(response).to render_template(:form)
        expect(form_errors(:school_calendar_classroom_step_id)).to include(error_message)
      end

      it 'requires the step of the calendar the classroom follows' do
        create_daily_note(classroom_with_own_calendar, classroom_step)

        post_step_report(
          classroom_with_own_calendar,
          school_calendar_step_id: '',
          school_calendar_classroom_step_id: ''
        )

        expect(response).to render_template(:form)
        expect(form_errors(:school_calendar_classroom_step_id)).to include('não pode ficar em branco')
      end

      it 'rejects a school step and a classroom step sent together' do
        create_daily_note(classroom_with_own_calendar, classroom_step)

        post_step_report(
          classroom_with_own_calendar,
          school_calendar_step_id: school_step.id,
          school_calendar_classroom_step_id: classroom_step.id
        )

        expect(response).to render_template(:form)
        expect(form_errors(:school_calendar_classroom_step_id)).to include(error_message)
      end

      it 'renders the report for a school step of a classroom that follows the school steps' do
        create_daily_note(classroom, school_step)
        expect(controller).to receive(:send_pdf).with(anything, start_with('%PDF')) { controller.head(:ok) }

        post_step_report(classroom, school_calendar_step_id: school_step.id)
      end

      it 'renders the report for a classroom step of a classroom with its own calendar' do
        create_daily_note(classroom_with_own_calendar, classroom_step)
        expect(controller).to receive(:send_pdf).with(anything, start_with('%PDF')) { controller.head(:ok) }

        post_step_report(classroom_with_own_calendar, school_calendar_classroom_step_id: classroom_step.id)
      end

      it 'accepts a classroom step of the chosen classroom' do
        post_step_report(classroom_with_own_calendar, school_calendar_classroom_step_id: classroom_step.id)

        expect(form_errors(:school_calendar_classroom_step_id)).to be_empty
      end
    end
  end

  describe 'GET #fetch_step' do
    def fetch_step(classroom)
      get :fetch_step, params: { locale: 'pt-BR', format: 'json', classroom_id: classroom.id }
    end

    it 'returns the school steps for a classroom that follows the school steps' do
      fetch_step(classroom)

      expect(JSON.parse(response.body)['step_type']).to eq(StepTypes::GENERAL)
      expect(response_ids('steps')).to match_array(school_calendar.steps.map(&:id))
    end

    it 'returns the classroom steps for a classroom with its own calendar' do
      classroom_with_own_calendar = create(
        :classroom,
        :with_classroom_trimester_steps,
        school_calendar: school_calendar,
        year: school_calendar.year,
        unity: unity
      )

      fetch_step(classroom_with_own_calendar)

      expect(JSON.parse(response.body)['step_type']).to eq(StepTypes::CLASSROOM)
      expect(response_ids('steps')).to match_array(classroom_with_own_calendar.calendar.classroom_steps.map(&:id))
    end
  end
end
