class ConceptualExamsController < ApplicationController
  include DateValidation
  include ClassroomReach

  has_scope :page, default: 1
  has_scope :per, default: 10

  before_action :require_current_classroom
  before_action :require_current_teacher
  before_action :require_allow_to_modify_prev_years, only: [:create, :update, :destroy]
  before_action :allow_teacher_modify_prev_years, only: [:create, :update]
  before_action :view_data, only: [:edit, :show]

  def index
    set_options_by_user
    set_filters
    status = (params[:filter] || []).delete(:by_status)

    fetch_conceptual_exams_by_user
    check_status(status)

    authorize @conceptual_exams
  end

  def new
    set_options_by_user
    discipline_score_types = (teacher_differentiated_discipline_score_types + teacher_discipline_score_types).uniq

    not_concept_score = discipline_score_types.none? do |discipline_score_type|
      [ScoreTypes::CONCEPT, ScoreTypes::NUMERIC_AND_CONCEPT].include?(discipline_score_type)
    end

    if not_concept_score
      if current_user.current_role_is_admin_or_employee? || teacher_has_no_conceptual_disciplines?
        redirect_to(
          conceptual_exams_path,
          alert: t('conceptual_exams.new.current_discipline_does_not_have_conceptual_exam')
        ) && return
      end
    end

    return if performed?

    @conceptual_exam = ConceptualExam.new(
      unity_id: current_unity.id,
      classroom_id: current_user_classroom.id,
      recorded_at: Date.current
    ).localized

    @conceptual_exam.assign_attributes(resource_params) if params[:conceptual_exam].present?
    @conceptual_exam.classroom ||= current_user_classroom

    authorize @conceptual_exam

    fetch_collections

    (@disciplines || []).each do |discipline|
      @conceptual_exam.conceptual_exam_values.build(
        conceptual_exam: @conceptual_exam,
        discipline: discipline
      )
    end

    mark_exempted_disciplines if @conceptual_exam.conceptual_exam_values.any?
  end

  def create
    begin
      set_options_by_user
      @conceptual_exam = find_or_initialize_conceptual_exam

      authorize @conceptual_exam

      @conceptual_exam.assign_attributes(resource_params)
      @conceptual_exam.merge_conceptual_exam_values
      @conceptual_exam.step_number = @conceptual_exam.step.try(:step_number)
      @conceptual_exam.teacher_id = current_teacher_id
      @conceptual_exam.current_user = current_user

      render :new and return unless @conceptual_exam.save

      ProductAnalytics.track(
        'notas_lancadas',
        tipo: 'conceitual',
        acao: @conceptual_exam.previous_changes.key?('id') ? 'criado' : 'atualizado',
        turma_id: @conceptual_exam.classroom_id,
        etapa: @conceptual_exam.step_number
      )
      respond_to_save
    rescue ActiveRecord::RecordNotUnique
      retry
    end
    return if performed?

    fetch_collections
    mark_not_existing_disciplines_as_invisible
    render :new
  end

  def update
    set_options_by_user
    @conceptual_exam = ConceptualExam.find(params[:id])
    authorize_classroom_reach(@conceptual_exam.classroom_id)
    @conceptual_exam.assign_attributes(teacher_disciplines_resource_params)
    @conceptual_exam.teacher_id = current_teacher_id
    @conceptual_exam.current_user = current_user

    authorize @conceptual_exam

    if @conceptual_exam.save
      ProductAnalytics.track(
        'notas_lancadas',
        tipo: 'conceitual',
        acao: 'atualizado',
        turma_id: @conceptual_exam.classroom_id,
        etapa: @conceptual_exam.step_number
      )
      respond_to_save
    else
      set_options_by_user
      fetch_collections
      mark_not_existing_disciplines_as_invisible
      mark_persisted_disciplines_as_invisible if @conceptual_exam.conceptual_exam_values.any? { |value| value.new_record? }

      render :edit
    end
  end

  def destroy
    @conceptual_exam = ConceptualExam.find(params[:id]).localized
    authorize_classroom_reach(@conceptual_exam.classroom_id)
    @conceptual_exam.unity_id = @conceptual_exam.classroom.unity_id
    @classroom = @conceptual_exam.classroom
    @conceptual_exam.step_id = find_step_id
    @conceptual_exam.validation_type = :destroy

    allow_teacher_modify_prev_years

    authorize @conceptual_exam

    if @conceptual_exam.valid?
      ConceptualExamValue.by_conceptual_exam_id(@conceptual_exam.id)
        .destroy_all

      @conceptual_exam.destroy unless ConceptualExamValue.by_conceptual_exam_id(@conceptual_exam.id).any?
    end

    respond_with @conceptual_exam, location: conceptual_exams_path
  end

  def history
    @conceptual_exam = ConceptualExam.find(params[:id]).localized

    authorize @conceptual_exam
    authorize_classroom_reach(@conceptual_exam.classroom_id)

    respond_with @conceptual_exam
  end

  def exempted_disciplines
    classroom = Classroom.find(params[:classroom_id])
    step = steps_fetcher(classroom).step_by_id(params[:step_id])
    student_enrollments = student_enrollments(step.start_at, step.end_at, classroom)

    exempted_disciplines = student_enrollments.find do |item|
      item[:student_id] == params[:student_id].to_i
    end.try(:exempted_disciplines)

    if exempted_disciplines
      render json: exempted_disciplines.try(:by_step_number, step.to_number)
    else
      render json: nil, :status => 422
    end
  end

  def dependence_disciplines
    return if params[:classroom_id].blank? || params[:student_id].blank?

    discipline_ids = StudentEnrollmentDependence.discipline_ids_for(params[:student_id], params[:classroom_id])

    render json: { discipline_ids: discipline_ids }
  end

  def fetch_students
    return if params[:classroom_id].blank? || params[:discipline_id].blank? || params[:date].blank?

    date = parse_date(params[:date])

    # Sem data não há como montar a lista. Responde erro para a tela avisar o usuário, em
    # vez de devolver corpo vazio, que ela interpretaria como turma sem alunos.
    return render json: { students: [] }, status: :unprocessable_entity if date.blank?

    classroom = Classroom.find(params[:classroom_id])
    discipline = Discipline.find(params[:discipline_id])

    student_enrollments = StudentEnrollmentsList.new(
      classroom: classroom,
      discipline: discipline,
      score_type: StudentEnrollmentScoreTypeFilters::CONCEPT,
      date: date,
      search_type: :by_date
    ).student_enrollments

    situations = StudentSituationsFetcher.call(
      enrollment_ids: student_enrollments.map(&:id),
      classroom: classroom,
      discipline: discipline,
      date: date
    )

    students = student_enrollments.map do |enrollment|
      {
        id: enrollment.id,
        student_id: enrollment.student_id,
        student: { id: enrollment.student_id, name: enrollment.student.name },
        in_active_search: situations[:enrollments_in_active_search].include?(enrollment.id),
        in_dependence: situations[:dependencies][enrollment.id].present?,
        inactive_on_date: !situations[:active_on_date_ids].include?(enrollment.id)
      }
    end

    render json: { students: students }
  end

  def find_conceptual_exam_by_student
    render json: find_conceptual_exam.try(:id)
  end

  def find_step_number_by_classroom
    classroom = Classroom.find(params[:classroom_id])
    step_numbers = StepsFetcher.new(classroom)&.steps
    steps = step_numbers.map { |step| { id: step.id, description: step.to_s } }

    render json: steps.to_json
  end

  def fetch_score_type
    return if params[:classroom_id].blank?

    classroom = Classroom.find(params[:classroom_id])

    discipline_score_types = (teacher_differentiated_discipline_score_types(classroom) +
                              teacher_discipline_score_types(classroom)).uniq

    not_concept_score = discipline_score_types.compact.none? do |type|
      [ScoreTypes::CONCEPT, ScoreTypes::NUMERIC_AND_CONCEPT].include?(type)
    end

    render json: not_concept_score
  end

  def fetch_students_by_classroom
    students = Student.joins(:conceptual_exams)
                    .where(conceptual_exams: { classroom_id: params[:classroom_id] })
                    .distinct
                    .ordered
                    .pluck(:id, :name)

    students_data = students.map { |id, name| { id: id, name: name } }

    render json: students_data.to_json
  end

  def fetch_period
    return if params[:classroom_id].blank?

    render json: TeacherPeriodFetcher.new(
      current_teacher.id,
      params[:classroom_id],
      current_user_discipline
    ).teacher_period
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

  private

  def view_data
    @conceptual_exam = ConceptualExam.find(params[:id]).localized
    @conceptual_exam.unity_id = @conceptual_exam.classroom.unity_id
    @classroom = @conceptual_exam.classroom
    @conceptual_exam.step_id = find_step_id

    authorize @conceptual_exam
    authorize_classroom_reach(@conceptual_exam.classroom_id)

    return if redirect_to_index_if_classroom_year_mismatch

    set_options_by_user
    fetch_collections
    add_missing_disciplines
    mark_not_assigned_disciplines_for_destruction
    mark_not_existing_disciplines_as_invisible
    mark_exempted_disciplines
  end

  def resource_params
    params.require(:conceptual_exam).permit(
      :unity_id,
      :classroom_id,
      :recorded_at,
      :student_id,
      :step_id,
      conceptual_exam_values_attributes: [
        :id,
        :discipline_id,
        :value,
        :exempted_discipline,
        :_destroy
      ]
    )
  end

  # O lançamento guarda num registro só os conceitos de todos os professores da turma, e o
  # formulário de edição envia também as linhas ocultas das disciplinas dos outros. Só passam
  # os valores das disciplinas que o editar mostra ao professor, apuradas no lançamento salvo
  def teacher_disciplines_resource_params
    permitted = resource_params
    values_attributes = permitted[:conceptual_exam_values_attributes]
    return permitted if values_attributes.blank?

    values_attributes = values_attributes.values if values_attributes.is_a?(ActionController::Parameters)
    discipline_ids = teacher_discipline_ids

    permitted.merge(
      conceptual_exam_values_attributes: values_attributes.select do |value_attributes|
        (value_discipline_ids(value_attributes) - discipline_ids).empty?
      end
    )
  end

  # Mesmo portão do editar (fetch_collections): sem a etapa no calendário da turma, vale o
  # conjunto de set_options_by_user, que é o que o editar mostra
  def teacher_discipline_ids
    fetch_unities_classrooms_disciplines_by_teacher if @conceptual_exam.step.present?
    @disciplines.map(&:id)
  end

  # Disciplinas que o valor enviado alcança: a informada e, para valor existente, a gravada,
  # que é a que vale ao atualizar. Id de valor de outro lançamento não alcança nenhuma
  def value_discipline_ids(value_attributes)
    discipline_ids = [value_attributes[:discipline_id].to_i]
    return discipline_ids if value_attributes[:id].blank?

    persisted_value = @conceptual_exam.conceptual_exam_values.find do |conceptual_exam_value|
      conceptual_exam_value.id == value_attributes[:id].to_i
    end

    discipline_ids << (persisted_value ? persisted_value.discipline_id : 0)
  end

  def find_step_id
    steps_fetcher(@classroom).step(@conceptual_exam.step_number).try(:id)
  end

  def find_conceptual_exam
    classroom = Classroom.find(resource_params[:classroom_id])

    ConceptualExam.by_classroom(resource_params[:classroom_id])
      .by_student_id(resource_params[:student_id])
      .by_step_id(classroom, resource_params[:step_id])
      .first
  end

  def find_or_initialize_conceptual_exam
    conceptual_exam = find_conceptual_exam

    if conceptual_exam.blank?
      conceptual_exam = ConceptualExam.new(
        classroom_id: resource_params[:classroom_id],
        student_id: resource_params[:student_id],
        recorded_at: resource_params[:recorded_at],
        step_id: resource_params[:step_id]
      )
    end

    conceptual_exam
  end

  def add_missing_disciplines
    missing_disciplines.each do |missing_discipline|
      @conceptual_exam.conceptual_exam_values.build(
        conceptual_exam: @conceptual_exam,
        discipline: missing_discipline
      )
    end
  end

  def missing_disciplines
    missing_disciplines = []

    grades = @conceptual_exam.classroom.grades
    current_step = @conceptual_exam.step_number.to_s

    disciplines_in_grade_ids = SchoolCalendarDisciplineGrade.where(
      school_calendar: current_school_calendar,
      grade: grades
    ).pluck(:discipline_id, :steps).flat_map do |discipline_id, steps|
      discipline_id if steps.nil? || steps.include?(current_step)
    end.compact

    filter_discipline = @disciplines.select { |d| d.id.in?(disciplines_in_grade_ids) }

    (filter_discipline || []).each do |discipline|
      is_missing = @conceptual_exam.conceptual_exam_values.none? do |conceptual_exam_value|
        conceptual_exam_value.discipline.id == discipline.id
      end

      missing_disciplines << discipline if is_missing
    end

    missing_disciplines
  end

  def mark_not_assigned_disciplines_for_destruction
    @conceptual_exam.conceptual_exam_values.where.not(discipline_id: disciplines_with_assignment).each do |conceptual_exam_value|
      conceptual_exam_value.mark_for_destruction
    end
  end

  # Professor sem disciplina no lançamento não vê nenhuma linha: as que restam são de outros professores
  def mark_not_existing_disciplines_as_invisible
    @conceptual_exam.conceptual_exam_values.each do |conceptual_exam_value|
      discipline_exists = @disciplines.any? do |discipline|
        conceptual_exam_value.discipline.id == discipline.id
      end

      conceptual_exam_value.mark_as_invisible unless discipline_exists
    end
  end

  def mark_persisted_disciplines_as_invisible
    @conceptual_exam.conceptual_exam_values.each do |conceptual_exam_value|
      discipline_exists = @disciplines.any? do |discipline|
        conceptual_exam_value.new_record?
      end

      conceptual_exam_value.mark_as_invisible unless discipline_exists
    end
  end

  def mark_exempted_disciplines
    return if @conceptual_exam.recorded_at.blank? || @conceptual_exam.step.blank?

    @student_enrollments ||= student_enrollments(
      @conceptual_exam.step.start_at,
      @conceptual_exam.step.end_at,
      @conceptual_exam.classroom,
      @conceptual_exam.discipline
    )

    if current_student_enrollment = @student_enrollments.find { |item| item[:student_id] == @conceptual_exam.student_id }
      exempted_disciplines = current_student_enrollment.exempted_disciplines

      @conceptual_exam.conceptual_exam_values.each do |conceptual_exam_value|
        conceptual_exam_value.exempted_discipline = student_exempted_from_discipline?(conceptual_exam_value.discipline_id, exempted_disciplines)
      end
    end
  end

  def disciplines_with_assignment
    TeacherDisciplineClassroom.by_classroom(@conceptual_exam.classroom_id)
      .by_year(current_school_calendar.year)
      .pluck(:discipline_id)
      .uniq
  end

  def fetch_collections
    if @conceptual_exam.step_id.present? && @conceptual_exam.student_id.present?
      fetch_unities_classrooms_disciplines_by_teacher
      set_students
    end
  end

  def fetch_unities_classrooms_disciplines_by_teacher
    return if @conceptual_exam.recorded_at.blank?

    fetcher = UnitiesClassroomsDisciplinesByTeacher.new(
      current_teacher.id,
      @conceptual_exam.classroom.unity_id,
      @conceptual_exam.classroom_id
    )
    fetcher.fetch!

    @disciplines = fetcher.disciplines
    @disciplines = @disciplines.by_score_type(ScoreTypes::CONCEPT, @conceptual_exam.try(:student_id), @conceptual_exam.classroom_id) if @disciplines.present?

    exempted_discipline_ids = ExemptedDisciplinesInStep.discipline_ids(
      @conceptual_exam.classroom_id,
      @conceptual_exam.step_number
    )

    @disciplines = @disciplines.not_grouper
      .where.not(id: exempted_discipline_ids)
      .where(id: disciplines_in_grade)

    dependency_discipline_ids = StudentEnrollmentDependence.discipline_ids_for(
      @conceptual_exam.student_id, @conceptual_exam.classroom_id
    )
    @disciplines = @disciplines.where(id: dependency_discipline_ids) if dependency_discipline_ids.present?
  end

  def disciplines_in_grade
    school_calendar = @conceptual_exam.school_calendar

    SchoolCalendarDisciplineGrade.where(
      school_calendar_id: school_calendar.id,
      grade_id: student_grade_id
    ).pluck(:discipline_id)
  end

  def student_grade_id
    ClassroomsGrade.by_student_id(@conceptual_exam.student_id)
      .by_classroom_id(@conceptual_exam.classroom_id)
      .first
      .grade_id
  end

  def steps_fetcher(classroom)
    @steps_fetcher ||= StepsFetcher.new(classroom)
  end

  def student_enrollments(start_at, end_at, classroom = nil, discipline = current_user_discipline)
    classroom ||= @conceptual_exam.classroom
    @period = current_teacher_period(classroom) != Periods::FULL.to_i ? current_teacher_period(classroom) : nil

    StudentEnrollmentsList.new(
      classroom: classroom,
      discipline: discipline,
      start_at: start_at,
      end_at: end_at,
      score_type: StudentEnrollmentScoreTypeFilters::CONCEPT,
      search_type: :by_date_range,
      period: @period
    ).student_enrollments
  end

  def set_students
    @students = []

    if @conceptual_exam.classroom.present? && @conceptual_exam.recorded_at.present? && @conceptual_exam.step.present?
      @student_enrollments ||= student_enrollments(
        @conceptual_exam.step.start_at,
        @conceptual_exam.step.end_at,
        @conceptual_exam.classroom
      )

      if @conceptual_exam.student_id.present? &&
          @student_enrollments.find { |enrollment| enrollment[:student_id] == @conceptual_exam.student_id }.blank?
        @student_enrollments << StudentEnrollment.by_student(@conceptual_exam.student_id).first
      end

      @student_ids = @student_enrollments.collect(&:student_id)

      @students = Student.where(id: @student_ids).ordered
    end

    @students
  end

  def respond_to_save
    if params[:commit] == 'Salvar'
      respond_with @conceptual_exam, location: conceptual_exams_path
    else
      respond_with_next_conceptual_exam
    end
  end

  def respond_with_next_conceptual_exam
    next_conceptual_exam = fetch_next_conceptual_exam

    if next_conceptual_exam.present?
      if next_conceptual_exam.new_record?
        respond_with(
          @conceptual_exam,
          location: new_conceptual_exam_path(
            conceptual_exam: next_conceptual_exam.attributes.merge(step_id: @conceptual_exam.step_id)
          )
        )
      else
        respond_with(
          @conceptual_exam,
          location: edit_conceptual_exam_path(next_conceptual_exam)
        )
      end
    else
      respond_with(
        @conceptual_exam,
        location: new_conceptual_exam_path
      )
    end
  end

  def fetch_next_conceptual_exam
    next_student = fetch_next_student

    if next_student.present?
      next_conceptual_exam = ConceptualExam.find_or_initialize_by(
        classroom_id: @conceptual_exam.classroom_id,
        student_id: next_student.id,
        recorded_at: @conceptual_exam.recorded_at
      )
    end
  end

  def fetch_next_student
    @students = set_students

    if @students.present?
      next_student_index = @students.find_index(@conceptual_exam.student) + 1
      next_student_index = 0 if next_student_index == @students.length

      @students[next_student_index]
    end
  end

  def old_values
    return {} unless @conceptual_exam.classroom.present? && @conceptual_exam.student.present? && @conceptual_exam.step.present?

    @old_values ||= OldStepsConceptualValuesFetcher.new(@conceptual_exam.classroom, @conceptual_exam.student, @conceptual_exam.step).fetch
  end
  helper_method :old_values

  # Turma que o formulário usa para montar as etapas. É a turma do lançamento,
  # que pode diferir da turma corrente quando a tela é carregada por parâmetros.
  def form_classroom
    @conceptual_exam.classroom || current_user_classroom
  end
  helper_method :form_classroom

  def student_exempted_from_discipline?(discipline_id, exempted_disciplines)
    exempted_disciplines.by_discipline(discipline_id)
      .by_step_number(@conceptual_exam.step_number)
      .any?
  end

  def current_teacher_period(classroom = nil)
    classroom ||= @conceptual_exam.classroom

    TeacherPeriodFetcher.new(
      current_teacher.id,
      classroom.id,
      current_user.current_discipline_id
    ).teacher_period
  end

  def redirect_to_index_if_classroom_year_mismatch
    return if @classroom.year.to_i == current_school_calendar.year.to_i

    redirect_to conceptual_exams_path, alert: t(
      'conceptual_exams.edit.classroom_year_mismatch',
      record_year: @classroom.year,
      current_year: current_school_calendar.year
    )
  end

  def set_options_by_user
    if current_user.current_role_is_admin_or_employee?
      @classrooms ||= [current_user_classroom]
      @disciplines ||= [current_user_discipline]
    else
      fetch_linked_by_teacher
    end
  end

  def check_status(status)
    return unless status.present?

    @conceptual_exams = @conceptual_exams.by_status(@classrooms.to_a, current_teacher_id, status)
    params[:filter][:by_status] = status
  end

  def fetch_conceptual_exams_by_user
    @conceptual_exams = apply_scopes(
      ConceptualExamsFetcher.fetch!(
        user: current_user,
        teacher_id: current_teacher_id,
        unity: current_unity,
        classrooms: @classrooms,
        disciplines: @disciplines
      )
    )

    @steps = SchoolCalendarDecorator.current_steps_for_select2_by_classrooms(
      current_school_calendar,
      classrooms_for_steps_filter
    )
  end

  def fetch_linked_by_teacher
    @fetch_linked_by_teacher ||= TeacherClassroomAndDisciplineFetcher.fetch!(current_teacher.id, current_unity, current_school_year)
    @classrooms = @fetch_linked_by_teacher[:classrooms].by_score_type([ScoreTypes::CONCEPT, ScoreTypes::NUMERIC_AND_CONCEPT])
    @disciplines = @fetch_linked_by_teacher[:disciplines].by_score_type(ScoreTypes::CONCEPT)
  end

  def allow_teacher_modify_prev_years
    return if current_user.current_role_is_admin_or_employee?

    @classroom ||= Classroom.find(params[:conceptual_exam][:classroom_id])
    start_date = current_year_steps.first.start_date_for_posting
    end_date = current_year_steps.last.end_date_for_posting

    return if (start_date..end_date).to_a.include?(Date.current)

    flash[:alert] = t('errors.general.not_allowed_to_modify_prev_years')
    redirect_to root_path
  end

  def current_year_steps
    @current_year_steps ||= begin
                              steps = steps_fetcher(@classroom).steps if @classroom.present?
                              year = current_school_year || current_school_calendar.year
                              steps ||= SchoolCalendar.find_by(unity_id: current_unity.id, year: year).steps
                              steps
                            end
  end

  def set_filters
    normalize_filter_param
    params[:filter][:by_classroom_id] ||= current_user_classroom.id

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

  def teacher_has_no_conceptual_disciplines?
    TeacherDisciplineClassroom
      .where(teacher_id: current_teacher.id, classroom_id: current_user_classroom.id, active: true)
      .where(score_type: ScoreTypes::CONCEPT)
      .none?
  end
end
