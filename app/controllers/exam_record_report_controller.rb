class ExamRecordReportController < ApplicationController
  before_action :require_current_classroom
  before_action :require_current_unity
  before_action :require_current_teacher

  def form
    @exam_record_report_form = ExamRecordReportForm.new(
      unity_id: current_unity.id,
      classroom_id: current_user_classroom.id,
      discipline_id: current_user_discipline.id
    )

    set_options_by_user
    fetch_collections
  end

  def report
    @exam_record_report_form = ExamRecordReportForm.new(resource_params.merge(teacher_id: current_teacher.id))
    set_school_calendars

    return render_form unless @exam_record_report_form.valid?

    @report_data = @exam_record_report_form.classroom_steps? ? data_by_classroom_steps : data_by_school_steps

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

    steps_fetcher = StepsFetcher.new(Classroom.find(params[:classroom_id]))
    steps = steps_fetcher.steps.map { |step| { id: step.id, description: step.to_s } }

    render json: { step_type: steps_fetcher.step_type, steps: steps }
  end

  def classrooms
    return render json: { classrooms: [] } if params[:unity_id].blank?

    render json: { classrooms: select2_options(teacher_classrooms(params[:unity_id])) }
  end

  def disciplines
    return render json: { disciplines: [] } if params[:classroom_id].blank?

    render json: { disciplines: select2_options(teacher_disciplines(params[:classroom_id])) }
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
      test_setting: report_test_setting(step),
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

    render :form
  end

  # As casas decimais seguem a configuração de avaliação da turma do relatório, que pode
  # não ser a turma do perfil
  def report_test_setting(step)
    TestSettingFetcher.current(@exam_record_report_form.classroom, step)
  end

  def teacher_unities
    Unity.by_teacher(current_teacher.id).by_year(current_school_year).ordered
  end

  def teacher_classrooms(unity_id)
    Classroom.by_unity_and_teacher(unity_id, current_teacher.id).by_year(current_school_year).ordered
  end

  def teacher_disciplines(classroom_id)
    ExamRecordReportForm.teacher_disciplines(current_teacher.id, classroom_id)
  end

  def select2_options(records)
    records.map { |record| { id: record.id, name: record.to_s, text: record.to_s } }
  end

  def fetch_collections
    @school_calendar_steps = SchoolCalendarStep.where(school_calendar: current_school_calendar).ordered
    @school_calendar_classroom_steps = SchoolCalendarClassroomStep.by_classroom(current_user_classroom.id).ordered
  end

  def set_options_by_user
    # O campo Escola só é editável pelo administrador (view), então só ele recebe a lista
    @unities ||= current_user.admin? ? teacher_unities : [current_user_unity]

    @classrooms = teacher_classrooms(@exam_record_report_form.unity_id)
    @disciplines = teacher_disciplines(@exam_record_report_form.classroom_id)
  end

  # Roda antes da validação do formulário: escola ou turma em branco precisam chegar à
  # validação de presença, então a busca não pode levantar RecordNotFound
  def set_school_calendars
    school_calendar = CurrentSchoolCalendarFetcher.new(
      Unity.find_by(id: @exam_record_report_form.unity_id),
      Classroom.find_by(id: @exam_record_report_form.classroom_id),
      current_school_year
    ).fetch

    @school_calendar_steps = SchoolCalendarStep.where(school_calendar: school_calendar).ordered
    @school_calendar_classroom_steps = SchoolCalendarClassroomStep.by_classroom(@exam_record_report_form.classroom_id).ordered
  end
end
