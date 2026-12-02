class ComplementaryExamsController < ApplicationController
  include DateValidation
  include GrouperAreaDisciplines

  has_scope :page, default: 1
  has_scope :per, default: 10

  before_action :require_current_teacher
  before_action :require_allow_to_modify_prev_years, only: [:create, :update, :destroy]

  def index
    set_options_by_user
    set_filters

    @complementary_exams = fetch_complementary_exams

    if @step_id.present? && @step_classroom.present?
      @complementary_exams = @complementary_exams.by_step_id(@step_classroom, @step_id)
    end

    @steps = SchoolCalendarDecorator.current_steps_for_select2_by_classrooms(
      current_school_calendar,
      classrooms_for_steps_filter
    )

    authorize @complementary_exams
  end

  def new
    @complementary_exam = ComplementaryExam.new(
      unity: current_unity,
      classroom: current_user_classroom,
      discipline: current_user_posting_discipline
    ).localized

    set_options_by_user
    fetch_disciplines_by_classroom
  end

  def create
    @complementary_exam = ComplementaryExam.new.localized
    @complementary_exam.assign_attributes(resource_params.to_h)
    @complementary_exam.step_number = @complementary_exam.step.try(:step_number)
    @complementary_exam.teacher_id = current_teacher_id

    authorize @complementary_exam

    if @complementary_exam.save
      respond_with @complementary_exam, location: complementary_exams_path
    else
      set_options_by_user
      fetch_disciplines_by_classroom
      reload_students_list

      render :new
    end
  end

  def edit
    @complementary_exam = ComplementaryExam.find(params[:id])
    @complementary_exam.step_id = find_step_id
    @complementary_exam = @complementary_exam.localized

    set_options_by_user
    fetch_disciplines_by_classroom
    reload_students_list

    authorize @complementary_exam
  end

  def update
    @complementary_exam = ComplementaryExam.find(params[:id]).localized
    @complementary_exam.assign_attributes(resource_params.to_h)
    @complementary_exam.teacher_id = current_teacher_id
    @complementary_exam.current_user = current_user

    authorize @complementary_exam

    mark_students_not_found_for_destruction

    if @complementary_exam.save
      respond_with @complementary_exam, location: complementary_exams_path
    else
      set_options_by_user
      fetch_disciplines_by_classroom
      reload_students_list

      render :edit
    end
  end

  def destroy
    @complementary_exam = ComplementaryExam.find(params[:id])
    @complementary_exam.step_id = @complementary_exam.step.try(:id)
    @complementary_exam.destroy
    respond_with @complementary_exam, location: complementary_exams_path
  end

  def settings
    classroom = Classroom.find(params[:classroom_id])
    discipline = Discipline.find(params[:discipline_id])
    step = StepsFetcher.new(classroom).step_by_id(params[:step_id])

    render(json: _complementary_exam_settings(classroom, discipline, step))
  end

  def history
    @complementary_exam = ComplementaryExam.find(params[:id])

    authorize @complementary_exam

    respond_with @complementary_exam
  end

  def fetch_steps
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

  def fetch_students
    return if params[:classroom_id].blank? || params[:discipline_id].blank? || params[:date].blank?

    date = parse_date(params[:date])

    # Sem data não há como montar a lista. Responde erro para a tela avisar o usuário, em
    # vez de devolver corpo vazio, que ela interpretaria como turma sem alunos.
    return render json: { students: [] }, status: :unprocessable_entity if date.blank?

    classroom = Classroom.find(params[:classroom_id])
    discipline = Discipline.find(params[:discipline_id])
    step = StepsFetcher.new(classroom).step_by_date(date)
    with_recovery_note_in_step = ActiveRecord::Type::Boolean.new.cast(params[:with_recovery_note_in_step])

    student_enrollments = StudentEnrollmentsList.new(
      classroom: classroom,
      discipline: discipline,
      score_type: StudentEnrollmentScoreTypeFilters::NUMERIC,
      with_recovery_note_in_step: with_recovery_note_in_step,
      date: date,
      search_type: :by_date
    ).student_enrollments

    situations = StudentSituationsFetcher.call(
      enrollment_ids: student_enrollments.map(&:id),
      classroom: classroom,
      discipline: discipline,
      step_number: step&.to_number,
      date: date
    )

    students = student_enrollments.map do |enrollment|
      {
        id: enrollment.id,
        student: { id: enrollment.student_id, name: enrollment.student.name },
        in_active_search: situations[:enrollments_in_active_search].include?(enrollment.id),
        in_dependence: situations[:dependencies][enrollment.id].present?,
        inactive_on_date: !situations[:active_on_date_ids].include?(enrollment.id),
        exempted_from_discipline: situations[:exemptions][enrollment.id].present?
      }
    end

    render json: { students: students }
  end

  private

  def resource_params
    params.require(:complementary_exam).permit(
      :complementary_exam_setting_id,
      :unity_id,
      :classroom_id,
      :step_id,
      :discipline_id,
      :recorded_at,
      students_attributes: [
        :id,
        :student_id,
        :score,
        :active,
        :_destroy
      ]
    )
  end

  def find_step_id
    StepsFetcher.new(@complementary_exam.classroom).step(@complementary_exam.step_number).try(:id)
  end

  def complementary_exam_settings
    _complementary_exam_settings(
      current_user_classroom,
      @complementary_exam.try(:discipline),
      @complementary_exam.try(:step),
      @complementary_exam.try(:id)
    )
  end
  helper_method :complementary_exam_settings

  def _complementary_exam_settings(classroom, discipline, step, complementary_exam_id = nil)
    return [] unless classroom && discipline && step

    @complementary_exam_settings ||= ComplementaryExamSettingsFetcher.new(
      classroom,
      discipline,
      step,
      complementary_exam_id
    ).settings
  end
  helper_method :complementary_exam_settings

  def unities
    @unities ||= Unity.by_teacher(current_teacher.id).ordered
  end
  helper_method :unities

  def classrooms
    @classrooms ||= Classroom.where(id: current_user_classroom).ordered
  end
  helper_method :classrooms

  def disciplines
    @disciplines ||= Discipline.where(id: current_user_discipline).ordered
  end
  helper_method :disciplines

  def steps
    @steps ||= StepsFetcher.new(current_user_classroom).steps.ordered
  end
  helper_method :steps

  def fetch_student_enrollments
    return unless @complementary_exam.complementary_exam_setting && @complementary_exam.recorded_at

    @student_enrollments ||= StudentEnrollmentsList.new(
      classroom: @complementary_exam.classroom,
      discipline: @complementary_exam.discipline,
      score_type: StudentEnrollmentScoreTypeFilters::NUMERIC,
      with_recovery_note_in_step: @complementary_exam.complementary_exam_setting.affected_score == AffectedScoreTypes::STEP_RECOVERY_SCORE,
      date: @complementary_exam.recorded_at,
      search_type: :by_date
    ).student_enrollments
  end

  def reload_students_list
    return unless (student_enrollments = fetch_student_enrollments)
    return unless @complementary_exam.recorded_at

    situations = StudentSituationsFetcher.call(
      enrollment_ids: student_enrollments.map(&:id),
      classroom: @complementary_exam.classroom,
      discipline: @complementary_exam.discipline,
      step_number: @complementary_exam.step&.to_number,
      date: @complementary_exam.recorded_at
    )

    active_on_date_ids = situations[:active_on_date_ids]
    existing_by_student_id = @complementary_exam.students.group_by(&:student_id)
    active_enrollments = student_enrollments.select { |enrollment| active_on_date_ids.include?(enrollment.id) }
    student_ids_with_active_enrollment = active_enrollments.map(&:student_id)

    enrolled_student_ids = []
    @students = []

    student_enrollments.each do |student_enrollment|
      next unless (student = Student.find_by_id(student_enrollment.student_id))

      active_on_date = active_on_date_ids.include?(student_enrollment.id)
      exam_student = fetch_exam_student(
        existing_by_student_id: existing_by_student_id,
        student_id: student.id,
        active_on_date: active_on_date,
        student_has_active_enrollment: student_ids_with_active_enrollment.include?(student.id)
      )
      exam_student.active = active_on_date
      exam_student.dependence = situations[:dependencies][student_enrollment.id].present?
      exam_student.exempted_from_discipline = situations[:exemptions][student_enrollment.id].present?
      exam_student.in_active_search = situations[:enrollments_in_active_search].include?(student_enrollment.id)

      @students << exam_student
      enrolled_student_ids << student.id
    end

    @complementary_exam.students.select { |student| !enrolled_student_ids.include?(student.student_id) }.each(&:mark_for_destruction)

    StudentsDisplaySequencer.call(@students)
  end

  # Registro da linha desta matrícula. O aluno tem no máximo um registro salvo (índice único por aluno): a
  # primeira linha que o pede fica com ele e as demais recebem registro novo. A matrícula não enturmada na data,
  # de aluno que tem outra enturmada, recebe sempre registro novo — assim o salvo, com a nota, fica na linha
  # que grava.
  def fetch_exam_student(existing_by_student_id:, student_id:, active_on_date:, student_has_active_enrollment:)
    if !active_on_date && student_has_active_enrollment
      return @complementary_exam.students.build(student_id: student_id)
    end

    existing_by_student_id.fetch(student_id, []).shift || @complementary_exam.students.build(student_id: student_id)
  end

  def mark_students_not_found_for_destruction
    @complementary_exam.students.each do |student|
      student_exists = student.new_record? || resource_params[:students_attributes].any? do |student_params|
        student_params.last[:id].to_i == student.id
      end

      student.mark_for_destruction unless student_exists
    end
  end

  def fetch_complementary_exams
    complementary_exams = ComplementaryExam
                          .includes(:complementary_exam_setting, :unity, :classroom, :discipline)
                          .by_unity_id(current_unity.id)
                          .by_classroom_id(@classrooms.map(&:id))
                          .by_discipline_id(@disciplines.map(&:id))
                          .ordered

    apply_scopes(complementary_exams, filter_params_expanding_grouper)
  end

  def set_options_by_user
    if current_user.current_role_is_admin_or_employee?
      @classrooms ||= [current_user_classroom].compact
      @disciplines ||= current_user_disciplines_expanding_grouper
    else
      fetch_linked_by_teacher
    end
  end

  def fetch_linked_by_teacher
    @fetch_linked_by_teacher ||= TeacherClassroomAndDisciplineFetcher.fetch!(current_teacher.id, current_unity, current_school_year)
    @classrooms ||= @fetch_linked_by_teacher[:classrooms]
    @disciplines ||= @fetch_linked_by_teacher[:disciplines]
    @exam_rules_ids ||= @fetch_linked_by_teacher[:classroom_grades].map(&:exam_rule_id)
  end

  def fetch_disciplines_by_classroom
    return if current_user.current_role_is_admin_or_employee?

    classroom = @complementary_exam.classroom
    @disciplines = @disciplines.by_classroom(classroom).not_grouper
  end

  def set_filters
    normalize_filter_param
    params[:filter][:by_classroom_id] ||= current_user_classroom&.id
    params[:filter][:by_discipline_id] ||= current_user_discipline&.id

    @step_id = nil
    @step_classroom = nil
    step_from_classroom_id = nil

    if params[:filter][:by_step_id].present?
      step_value = params[:filter].delete(:by_step_id)
      @step_id, step_from_classroom_id = step_value.split(':')
      params[:filter][:by_classroom_id] = step_from_classroom_id
      @step_classroom = @classrooms.find { |c| c.id == step_from_classroom_id.to_i }
    end

    @filter = OpenStruct.new(params[:filter])
    @filter.by_step_id = @step_id.present? ? "#{@step_id}:#{step_from_classroom_id}" : nil
  end

  def classrooms_for_steps_filter
    filtered_classroom_id = params.dig(:filter, :by_classroom_id)
    classroom = @classrooms.find { |c| c.id == filtered_classroom_id.to_i }
    classroom ? [classroom] : @classrooms
  end
end
