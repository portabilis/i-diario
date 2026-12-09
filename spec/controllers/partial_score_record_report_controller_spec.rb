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

  describe 'POST #report without a classroom' do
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

  describe 'POST #report with the classroom chosen in the form' do
    let(:discipline) { create(:discipline) }
    let(:classroom) do
      create(
        :classroom,
        :with_classroom_semester_steps,
        :with_teacher_discipline_classroom,
        :with_student_enrollment_classroom,
        discipline: discipline
      )
    end

    before do
      # O envio grava o PDF em public/ e redireciona para ele; o spec só precisa do caminho até lá.
      allow(controller).to receive(:send_pdf)

      create_daily_note(classroom)
    end

    context 'when the profile has no classroom selected' do
      it 'builds the report with the classroom of the form' do
        post :report, params: {
          partial_score_record_report_form: report_params_for(classroom),
          locale: 'pt-BR'
        }

        expect(controller).to have_received(:send_pdf)
        expect(flash[:alert]).to be_blank
      end
    end

    context 'when the profile has another classroom selected' do
      let(:profile_classroom) { create(:classroom, :with_classroom_semester_steps) }
      let(:user) do
        create(
          :user,
          :with_user_role_administrator,
          current_unity_id: unity.id,
          current_school_year: school_calendar.year,
          current_classroom_id: profile_classroom.id
        )
      end

      before do
        create_test_setting(profile_classroom, number_of_decimal_places: 1)
        create_test_setting(classroom, number_of_decimal_places: 2)
      end

      it 'uses the test setting of the classroom of the form' do
        post :report, params: {
          partial_score_record_report_form: report_params_for(classroom),
          locale: 'pt-BR'
        }

        expect(controller.send(:report_test_setting).number_of_decimal_places).to eq(2)
      end
    end
  end

  def enrolled_student(classroom)
    classroom.student_enrollment_classrooms.first.student_enrollment.student
  end

  # A avaliação é lançada na data de hoje, então o passo do formulário precisa ser o que contém hoje.
  def current_classroom_step(classroom)
    classroom.calendar.classroom_steps.detect { |step| Date.current.between?(step.start_at, step.end_at) }
  end

  def create_daily_note(classroom)
    avaliation = create(
      :avaliation,
      school_calendar: classroom.calendar.school_calendar,
      classroom: classroom,
      discipline: classroom.teacher_discipline_classrooms.first.discipline,
      teacher_id: classroom.teacher_discipline_classrooms.first.teacher_id,
      test_date: Date.current
    )

    create(
      :daily_note_student,
      daily_note: create(:daily_note, avaliation: avaliation),
      student: enrolled_student(classroom)
    )
  end

  # A configuração é por unidade, então cada unidade do exemplo tem a sua, com escala própria.
  def create_test_setting(classroom, number_of_decimal_places:)
    create(
      :test_setting,
      :general_by_school,
      year: current_classroom_step(classroom).school_calendar.year,
      unities: [classroom.unity_id],
      grades: [],
      number_of_decimal_places: number_of_decimal_places
    )
  end

  def report_params_for(classroom)
    {
      unity_id: classroom.unity_id,
      classroom_id: classroom.id,
      students_ids: [enrolled_student(classroom).id],
      school_calendar_classroom_step_id: current_classroom_step(classroom).id
    }
  end
end
