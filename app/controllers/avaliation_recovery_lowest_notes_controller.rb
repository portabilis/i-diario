class AvaliationRecoveryLowestNotesController < ApplicationController
  include DateValidation
  include GrouperAreaDisciplines

  has_scope :page, default: 1
  has_scope :per, default: 10

  before_action :require_current_classroom
  before_action :require_current_teacher
  before_action :require_allow_to_modify_prev_years, only: [:create, :update, :destroy]
  before_action :arithmetic_test_setting

  def index
    set_options_by_user
    set_filters

    @lowest_note_recoverys = apply_scopes(AvaliationRecoveryLowestNote, filter_params_expanding_grouper)
                                            .includes(
                                              recovery_diary_record: [
                                                :unity,
                                                :classroom,
                                                :discipline
                                              ]
                                            )
                                            .by_classroom_id(@classrooms.map(&:id))
                                            .by_discipline_id(@disciplines.map(&:id))
                                            .ordered

    @steps = SchoolCalendarDecorator.current_steps_for_select2_by_classrooms(
      current_school_calendar,
      classrooms_for_steps_filter
    )

    authorize @lowest_note_recoverys
  end

  def new
    set_options_by_user

    @lowest_note_recovery = AvaliationRecoveryLowestNote.new.localized
    @lowest_note_recovery.build_recovery_diary_record(
      classroom_id: current_user_classroom.id,
      discipline_id: current_user_posting_discipline&.id
    )
    @lowest_note_recovery.recovery_diary_record.unity = current_unity
    @students_lowest_note = StudentNotesInStepFetcher.new

    fetch_disciplines_by_classroom

    if current_test_setting.blank?
      flash[:error] = t('errors.avaliations.require_setting')

      redirect_to(avaliation_recovery_lowest_notes_path)
    end

    return if performed?

    @number_of_decimal_places = current_test_setting.number_of_decimal_places
  end

  def create
    @lowest_note_recovery = AvaliationRecoveryLowestNote.new.localized
    @lowest_note_recovery.assign_attributes(resource_params.to_h)
    @lowest_note_recovery.step_number = @lowest_note_recovery.step.try(:step_number)
    @lowest_note_recovery.recovery_diary_record.teacher_id = current_teacher_id

    authorize @lowest_note_recovery

    if @lowest_note_recovery.save
      ProductAnalytics.track(
        'recuperacao_lancada',
        tipo: 'menor_nota',
        acao: 'criado',
        turma_id: @lowest_note_recovery.classroom_id,
        disciplina_id: @lowest_note_recovery.discipline_id
      )
      respond_with @lowest_note_recovery, location: avaliation_recovery_lowest_notes_path
    else
      set_options_by_user
      fetch_disciplines_by_classroom
      fetch_data

      render :new
    end
  end

  def edit
    set_options_by_user

    @lowest_note_recovery = AvaliationRecoveryLowestNote.find(params[:id]).localized
    step_number = @lowest_note_recovery.step_number
    @lowest_note_recovery.step_id = steps_fetcher.step(step_number).try(:id)
    fetch_disciplines_by_classroom

    if @lowest_note_recovery.step_id.blank?
      recorded_at = @lowest_note_recovery.recorded_at
      flash[:alert] = t('errors.general.calendar_step_not_found', date: recorded_at)

      return redirect_to avaliation_recovery_lowest_notes_path
    end

    authorize @lowest_note_recovery

    fetch_data
  end

  def update
    @lowest_note_recovery = AvaliationRecoveryLowestNote.find(params[:id]).localized
    @lowest_note_recovery.assign_attributes(resource_params.to_h)
    @lowest_note_recovery.recovery_diary_record.teacher_id = current_teacher_id
    @lowest_note_recovery.recovery_diary_record.current_user = current_user

    authorize @lowest_note_recovery

    if @lowest_note_recovery.save
      ProductAnalytics.track(
        'recuperacao_lancada',
        tipo: 'menor_nota',
        acao: 'atualizado',
        turma_id: @lowest_note_recovery.classroom_id,
        disciplina_id: @lowest_note_recovery.discipline_id
      )
      respond_with @lowest_note_recovery, location: avaliation_recovery_lowest_notes_path
    else
      set_options_by_user
      fetch_disciplines_by_classroom
      fetch_data

      render :edit
    end
  end

  def history
    # O template compartilhado de histórico lê o registro de uma variável de instância com o nome
    # do controller, e não de @lowest_note_recovery como o resto desta tela.
    @avaliation_recovery_lowest_note = AvaliationRecoveryLowestNote.find(params[:id])

    authorize @avaliation_recovery_lowest_note

    respond_with @avaliation_recovery_lowest_note
  end

  def destroy
    @lowest_note_recovery = AvaliationRecoveryLowestNote.find(params[:id])

    @lowest_note_recovery.recovery_diary_record.destroy

    respond_with @lowest_note_recovery, location: avaliation_recovery_lowest_notes_path
  end

  def fetch_step
    return if params[:classroom_id].blank?

    classroom = Classroom.find(params[:classroom_id])
    step_numbers = StepsFetcher.new(classroom)&.steps

    render json: step_numbers.to_json
  end

  def fetch_steps_for_filter
    set_options_by_user
    classroom_id = params[:classroom_id]

    classrooms = if classroom_id.present? && classroom_id != 'empty'
                   classroom = @classrooms.find { |c| c.id == classroom_id.to_i }
                   classroom ? [classroom] : @classrooms
                 else
                   @classrooms
                 end

    steps = SchoolCalendarDecorator.current_steps_for_select2_by_classrooms(
      current_school_calendar,
      classrooms
    )

    render json: steps
  end

  def fetch_exam_setting_arithmetic
    return if params[:classroom_id].blank?

    classroom = Classroom.find(params[:classroom_id])
    exam_setting = TestSettingFetcher.current(classroom)

    render json: exam_setting.arithmetic_calculation_type?
  end

  def resource_params
    params.require(:avaliation_recovery_lowest_note).permit(
      :step_id,
      :recorded_at,
      recovery_diary_record_attributes: [
        :id,
        :unity_id,
        :classroom_id,
        :discipline_id,
        :recorded_at,
        students_attributes: [
          :id,
          :student_id,
          :score,
          :_destroy
        ]
      ]
    )
  end

  def fetch_data
    @students_lowest_note = StudentNotesInStepFetcher.new
    @students = []

    reload_students_list

    add_missing_students(fetch_students || [])

    StudentsDisplaySequencer.call(@students)

    @number_of_decimal_places = current_test_setting&.number_of_decimal_places
  end

  def steps_fetcher
    @steps_fetcher ||= StepsFetcher.new(current_user_classroom)
  end

  def set_options_by_user
    if current_user.current_role_is_admin_or_employee?
      @classrooms ||= [current_user_classroom]
      @disciplines ||= current_user_disciplines_expanding_grouper
    else
      fetch_linked_by_teacher
    end
  end

  def fetch_linked_by_teacher
    @fetch_linked_by_teacher ||= TeacherClassroomAndDisciplineFetcher.fetch!(
      current_teacher.id,
      current_unity,
      current_school_year
    )
    @disciplines ||= @fetch_linked_by_teacher[:disciplines]
    @classrooms ||= @fetch_linked_by_teacher[:classrooms]
  end

  def test_setting
    @test_setting ||= TestSettingFetcher.current(current_user_classroom, @lowest_note_recovery.step)
  end

  def decimal_places
    test_setting.number_of_decimal_places
  end
  helper_method :decimal_places

  def add_missing_students(students_in_recovery)
    students_missing = students_in_recovery.select do |student_in_recovery|
      @students.none? do |student|
        student.student.id == student_in_recovery.id
      end
    end

    students_missing.each do |student_missing|
      student = @lowest_note_recovery.recovery_diary_record.students.build(student: student_missing)
      @students << student
    end
  end

  def api_configuration
    IeducarApiConfiguration.current
  end

  def fetch_students
    recovery_diary_record = @lowest_note_recovery.recovery_diary_record
    return unless recovery_diary_record.recorded_at

    StudentEnrollmentsList.new(
      classroom: recovery_diary_record.classroom,
      discipline: recovery_diary_record.discipline,
      score_type: StudentEnrollmentScoreTypeFilters::NUMERIC,
      date: recovery_diary_record.recorded_at,
      search_type: :by_date
    ).student_enrollments.map(&:student)
  end

  def fetch_students_enrollments
    recovery_diary_record = @lowest_note_recovery.recovery_diary_record
    return unless recovery_diary_record.recorded_at

    StudentEnrollmentsList.new(
      classroom: recovery_diary_record.classroom,
      discipline: recovery_diary_record.discipline,
      score_type: StudentEnrollmentScoreTypeFilters::NUMERIC,
      date: recovery_diary_record.recorded_at,
      search_type: :by_date
    ).student_enrollments
  end

  def reload_students_list
    return unless (student_enrollments = fetch_students_enrollments)

    recovery_diary_record = @lowest_note_recovery.recovery_diary_record

    return unless recovery_diary_record.recorded_at

    situations = StudentSituationsFetcher.call(
      enrollment_ids: student_enrollments.map(&:id),
      classroom: recovery_diary_record.classroom,
      discipline: recovery_diary_record.discipline,
      step_number: @lowest_note_recovery.step&.to_number,
      date: recovery_diary_record.recorded_at
    )

    existing_by_student_id = recovery_diary_record.students.index_by(&:student_id)

    @students = []

    student_enrollments.each do |student_enrollment|
      next unless (student = Student.find_by(id: student_enrollment.student_id))

      note_student = existing_by_student_id[student.id] ||
        recovery_diary_record.students.build(student: student)

      note_student.active = situations[:active_on_date_ids].include?(student_enrollment.id)
      note_student.dependence = situations[:dependencies][student_enrollment.id].present?
      note_student.exempted_from_discipline = situations[:exemptions][student_enrollment.id].present?
      note_student.in_active_search = situations[:enrollments_in_active_search].include?(student_enrollment.id)

      @students << note_student
    end

    @students
  end

  def exists_recovery_on_step
    return if params[:classroom_id].blank? || params[:step_id].blank? || params[:discipline_id].blank?

    classroom = Classroom.find(params[:classroom_id])

    render json: AvaliationRecoveryLowestNote.by_step_id(classroom, params[:step_id])
                                             .by_classroom_id(classroom.id)
                                             .by_discipline_id(params[:discipline_id])
                                             .exists?
  end

  def recorded_at_in_selected_step
    if params[:step_id].blank? || params[:recorded_at].blank? || params[:classroom_id].blank?
      return render json: nil
    end

    recorded_at = parse_date(params[:recorded_at])

    # Data inexistente não é o mesmo que data fora da etapa. Responde erro para a tela não
    # informar o motivo errado ao usuário.
    return render json: nil, status: :unprocessable_entity if recorded_at.blank?

    classroom = Classroom.find(params[:classroom_id])
    steps_fetcher = StepsFetcher.new(classroom)

    render json: steps_fetcher.step_belongs_to_date?(params[:step_id], recorded_at)
  end

  def arithmetic_test_setting
    return unless current_user.current_role_is_admin_or_employee?

    if current_test_setting.blank?
      flash[:error] = t('errors.avaliations.require_setting')

      return redirect_to(root_path)
    end

    return if current_test_setting.arithmetic_calculation_type?

    flash[:alert] = t('activerecord.errors.models.avaliation_recovery_lowest_note.test_setting_without_arithmetic_calculation_type')

    redirect_to root_path
  end

  def fetch_disciplines_by_classroom
    return if current_user.current_role_is_admin_or_employee?

    @disciplines = @disciplines.by_classroom(
      @lowest_note_recovery.recovery_diary_record.classroom
    ).not_grouper
  end

  def set_filters
    normalize_filter_param
    params[:filter][:by_classroom_id] ||= current_user_classroom.id
    params[:filter][:by_discipline_id] ||= current_user_discipline.id

    @step_id = nil
    step_from_classroom_id = nil

    if params[:filter][:by_step_id].present?
      step_value = params[:filter].delete(:by_step_id)
      @step_id, step_from_classroom_id = step_value.split(':')
      params[:filter][:by_classroom_id] = step_from_classroom_id

      step_scope_key = school_calendar_step_for_classroom(step_from_classroom_id.to_i)
      params[:filter][step_scope_key] = @step_id
    end

    @filter = OpenStruct.new(params[:filter])
    @filter.by_step_id = @step_id.present? ? "#{@step_id}:#{step_from_classroom_id}" : nil
  end

  def school_calendar_step_for_classroom(classroom_id)
    if current_school_calendar.classrooms.exists?(classroom_id: classroom_id)
      :by_school_calendar_classroom_step
    else
      :by_school_calendar_step
    end
  end

  def classrooms_for_steps_filter
    filtered_classroom_id = params.dig(:filter, :by_classroom_id)
    classroom = @classrooms.find { |c| c.id == filtered_classroom_id.to_i }
    classroom ? [classroom] : @classrooms
  end
end
