class ExamRecordReportController < ApplicationController
  before_action :require_current_classroom
  before_action :require_current_teacher

  def form
    @exam_record_report_form = ExamRecordReportForm.new(
      unity_id: current_unity.id,
      classroom_id: current_user_classroom.id,
      discipline_id: current_user_discipline.id
    )

    set_options_by_user
    fetch_collections
    fetch_disciplines_by_classroom
  end

  def report
    @exam_record_report_form = ExamRecordReportForm.new(resource_params)
    set_school_calendars

    return render_form unless @exam_record_report_form.valid?

    @report_data = @school_calendar_classroom_steps.any? ? data_by_classroom_steps : data_by_school_steps

    response = ReportGenerator.call(
      render_to_string(action: :report, layout: 'report_landscape'),
      driver: :pluto,
      as: :json
    )

    # O PDF é publicado em uma URL própria em vez de devolvido no corpo do POST: ao salvar um
    # PDF exibido na aba, o navegador refaz a requisição da mesma URL como GET, o que aqui
    # devolveria o formulário em HTML no lugar do arquivo.
    send_pdf(t('routes.exam_record_report'), response.body)
  rescue RestClient::Exception, RestClient::Exceptions::Timeout, Errno::ECONNREFUSED, SocketError => e
    Honeybadger.notify(
      e,
      context: {
        classroom_id: resource_params[:classroom_id],
        discipline_id: resource_params[:discipline_id],
        school_calendar_step_id: resource_params[:school_calendar_step_id],
        school_calendar_classroom_step_id: resource_params[:school_calendar_classroom_step_id]
      }
    )

    flash.now[:alert] = t('errors.general.report_generation_failed')

    render_form
  end

  def fetch_step
    return if params[:classroom_id].blank?

    classroom = Classroom.find(params[:classroom_id])
    step_numbers = StepsFetcher.new(classroom)&.steps
    steps = step_numbers.map { |step| { id: step.id, description: step.to_s } }

    render json: steps.to_json
  end

  private

  def resource_params
    params.require(:exam_record_report_form).permit(:unity_id,
                                                    :classroom_id,
                                                    :discipline_id,
                                                    :school_calendar_step_id,
                                                    :school_calendar_classroom_step_id)
  end

  def data_by_school_steps
    report_data(
      year: current_school_year,
      step: @exam_record_report_form.step,
      daily_notes: @exam_record_report_form.daily_notes
    )
  end

  def data_by_classroom_steps
    report_data(
      year: current_school_calendar.year,
      step: @exam_record_report_form.classroom_step,
      daily_notes: @exam_record_report_form.daily_notes_classroom_steps
    )
  end

  def report_data(year:, step:, daily_notes:)
    ExamRecordReportData.call(
      entity_configuration: current_entity_configuration,
      teacher: current_teacher,
      year: year,
      school_calendar_step: step,
      test_setting: current_test_setting_step(step),
      daily_notes: daily_notes,
      info_students: @exam_record_report_form.filter_unique_students,
      complementary_exams: @exam_record_report_form.complementary_exams,
      school_term_recoveries: @exam_record_report_form.school_term_recoveries,
      recovery_lowest_notes: @exam_record_report_form.recovery_lowest_notes?,
      lowest_notes: @exam_record_report_form.lowest_notes
    )
  end

  def render_form
    set_options_by_user
    set_school_calendars
    fetch_disciplines_by_classroom

    render :form
  end

  def fetch_linked_by_teacher
    @fetch_linked_by_teacher ||= TeacherClassroomAndDisciplineFetcher.fetch!(current_teacher.id, current_unity,
current_school_year)
    classroom_id = @exam_record_report_form.classroom_id
    @disciplines ||= @fetch_linked_by_teacher[:disciplines].by_classroom_id(classroom_id)
                                                           .not_descriptor
    @classrooms ||= @fetch_linked_by_teacher[:classrooms]
  end

  def fetch_collections
    @school_calendar_steps = SchoolCalendarStep.where(school_calendar: current_school_calendar).ordered
    @school_calendar_classroom_steps = SchoolCalendarClassroomStep.by_classroom(current_user_classroom.id).ordered
  end

  def set_options_by_user
    @admin_or_teacher ||= current_user.current_role_is_admin_or_employee?
    @unities ||= @admin_or_teacher ? Unity.ordered : [current_user_unity]

    fetch_linked_by_teacher
  end

  def set_school_calendars
    school_calendar = CurrentSchoolCalendarFetcher.new(
      Unity.find(@exam_record_report_form.unity_id),
      Classroom.find(@exam_record_report_form.classroom_id),
      current_school_year
    ).fetch

    @school_calendar_steps = SchoolCalendarStep.where(school_calendar: school_calendar).ordered
    @school_calendar_classroom_steps = SchoolCalendarClassroomStep.by_classroom(@exam_record_report_form.classroom_id).ordered
  end

  def fetch_disciplines_by_classroom
    return if current_user.current_role_is_admin_or_employee?

    classroom_id = @exam_record_report_form.classroom_id
    @disciplines = @disciplines.by_classroom_id(classroom_id).not_descriptor
  end
end
