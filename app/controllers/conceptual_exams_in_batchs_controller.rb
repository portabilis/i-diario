class ConceptualExamsInBatchsController < ApplicationController
  include ClassroomReach

  has_scope :page, default: 1
  has_scope :per, default: 10

  before_action :require_current_classroom
  before_action :require_current_teacher
  before_action :adjusted_period
  before_action :require_allow_to_modify_prev_years, only: %i[create update destroy_multiple]
  before_action :require_specific_teacher
  before_action :authorize_classroom_change, only: %i[create create_or_update_multiple destroy_multiple]
  before_action :set_classroom_and_step, only: %i[create create_or_update_multiple]
  before_action :require_valid_recorded_at, only: :create

  def index
    normalize_filter_param

    step_id = params[:filter].delete(:by_step)
    status = params[:filter].delete(:by_status)

    @conceptual_exams = ConceptualExam.joins(:classroom)
                                      .by_unity(current_unity)
                                      .by_classroom(current_user_classroom)
                                      .by_teacher(current_teacher_id)

    @status = conceptual_exams_status(@conceptual_exams)

    @conceptual_exams = apply_scopes(@conceptual_exams)
                        .group('conceptual_exams.classroom_id, conceptual_exams.step_number')
                        .select('conceptual_exams.classroom_id, conceptual_exams.step_number, count(*)')

    if step_id.present?
      @conceptual_exams = @conceptual_exams.by_step_id(current_user_classroom, step_id)
      params[:filter][:by_step] = step_id
    end

    if status.present?
      @conceptual_exams = @conceptual_exams.by_status(current_user_classroom, current_teacher_id, status)
      params[:filter][:by_status] = status
    end

    authorize @conceptual_exams
  end

  def new
    discipline_score_types = (teacher_differentiated_discipline_score_types + teacher_discipline_score_types).uniq
    not_concept_score = discipline_score_types.none? do |discipline_score_type|
      discipline_score_type == ScoreTypes::CONCEPT
    end

    if not_concept_score
      redirect_to(
        conceptual_exams_path,
        alert: I18n.t('conceptual_exams.new.current_discipline_does_not_have_conceptual_exam')
      )
    end

    return if performed?

    @conceptual_exam = build_conceptual_exam
    authorize @conceptual_exam
  end

  def create
    date_on_step = @classroom_steps_fetcher.step_belongs_to_date?(@step.id, resource_params[:recorded_at])
    is_school_day = @step.try(:school_calendar)
                         .school_day?(
                           resource_params[:recorded_at].to_date,
                           nil,
                           resource_params[:classroom_id],
                           resource_params[:discipline_id]
                         )

    return render_form_with_error(I18n.t('errors.messages.not_school_term_day')) unless date_on_step && is_school_day

    @recorded_at = resource_params[:recorded_at]
    @conceptual_exams = []
    errors = []

    student_enrollments(@step.start_at, @step.end_at, @classroom).each do |student_enrollment|
      @conceptual_exams << base_service.find_or_initialize_conceptual_exam(
        student_enrollment.student_id,
        resource_params[:recorded_at],
        @classroom,
        current_teacher_id,
        current_user,
        @step
      )
    end

    @conceptual_exams.compact!
    mark_exempted_disciplines

    @conceptual_exam_values = @conceptual_exams.map do |conceptual_exam|
      conceptual_exam.assign_attributes(resource_params) unless conceptual_exam.persisted?

      conceptual_exam_value = conceptual_exam.conceptual_exam_values
                                             .find_or_initialize_by(discipline_id: current_user_discipline.id)

      if !conceptual_exam.persisted? && conceptual_exam_value.invalid?
        errors << conceptual_exam_value.errors
        break
      end

      conceptual_exam_value
    end

    if errors.present? || @conceptual_exams.empty?
      flash[:error] = t('conceptual_exams_in_batchs.messages.create_error')

      redirect_to new_conceptual_exams_in_batch_path
    else
      render :edit_multiple
    end
  end

  def create_or_update_multiple
    authorize_current_discipline(values_discipline_ids)

    conceptual_exams_creator = ConceptualExamsInBatchs::CreateOrUpdateMultiple.new(
      resource_params,
      current_teacher,
      current_user,
      @step
    )

    if conceptual_exams_creator.call!
      flash[:success] = t('conceptual_exams_in_batchs.messages.create_success')
      ProductAnalytics.track(
        'notas_lancadas',
        tipo: 'conceitual_em_lote',
        turma_id: @classroom.id,
        etapa: @step&.step_number
      )

      redirect_to conceptual_exams_in_batchs_path
    else
      flash[:alert] = t('conceptual_exams_in_batchs.messages.create_error')

      redirect_to new_conceptual_exams_in_batch_path
    end
  end

  def destroy_multiple
    authorize_current_discipline([params.require(:conceptual_exam)[:discipline_id]])

    conceptual_exams_destroyer = ConceptualExamsInBatchs::DestroyMultiple.new(params)

    destroyed = conceptual_exams_destroyer.call!

    if destroyed && conceptual_exams_destroyer.nothing_destroyed?
      flash[:warning] = t('conceptual_exams_in_batchs.messages.destroy_nothing')
    elsif destroyed
      flash[:success] = t('conceptual_exams_in_batchs.messages.destroy_success')
    else
      flash[:error] = t('conceptual_exams_in_batchs.messages.destroy_error')
    end

    redirect_to conceptual_exams_in_batchs_path
  end

  def get_steps
    return if params[:classroom_id].blank?

    render json: steps_to_select2(params[:classroom_id])
  end

  private

  def steps_to_select2(classroom_id)
    steps_to_select2 = []
    classroom = Classroom.find(classroom_id)
    steps = classroom_steps_fetcher(classroom).steps

    steps.each do |step|
      steps_to_select2 << OpenStruct.new(
        id: step.id,
        name: (step.try(:name) || step.to_s),
        text: (step.try(:text) || step.to_s)
      )
    end

    steps_to_select2
  end

  def resource_params
    params.require(:conceptual_exam).permit(
      :unity_id,
      :classroom_id,
      :recorded_at,
      :student_id,
      :step_id,
      conceptual_exam_values_attributes: %i[
        student_id
        id
        discipline_id
        value
        exempted_discipline
        _destroy
      ]
    )
  end

  def mark_exempted_disciplines
    return if @conceptual_exams.empty?

    first_conceptual_exam = @conceptual_exams.first
    return if first_conceptual_exam.recorded_at.blank? || first_conceptual_exam.step.blank?

    @student_enrollments ||= fetch_student_enrollments(first_conceptual_exam)

    @conceptual_exams.each do |conceptual_exam|
      mark_exempted_disciplines_for_exam(conceptual_exam)
    end
  end

  def fetch_student_enrollments(first_conceptual_exam)
    student_enrollments(first_conceptual_exam.step.start_at,
                        first_conceptual_exam.step.end_at, @classroom)
  end

  def mark_exempted_disciplines_for_exam(conceptual_exam)
    current_enrollment = current_student_enrollment(conceptual_exam.student_id)
    return unless current_enrollment

    exempted_disciplines = current_enrollment.exempted_disciplines

    conceptual_exam.conceptual_exam_values.each do |conceptual_exam_value|
      conceptual_exam_value.exempted_discipline = student_exempted_from_discipline?(
        conceptual_exam_value.discipline_id, exempted_disciplines
      )
    end
  end

  def current_student_enrollment(student_id)
    @student_enrollments.find { |item| item[:student_id] == student_id }
  end

  # Nome próprio porque o ApplicationController#steps_fetcher, sem argumento e memoizado em
  # @steps_fetcher, é chamado pela checagem de anos letivos encerrados
  def classroom_steps_fetcher(classroom)
    StepsFetcher.new(classroom)
  end

  def student_enrollments(start_at, end_at, classroom)
    cache_key = [
      'conceptual_exams_in_batch_student_enrollments',
      current_entity.id,
      classroom.id,
      current_user_discipline&.id,
      @period,
      start_at,
      end_at
    ]

    Rails.cache.fetch(cache_key, expires_in: 10.minutes) do
      StudentEnrollmentsList.new(
        classroom: classroom,
        discipline: current_user_discipline,
        start_at: start_at,
        end_at: end_at,
        score_type: StudentEnrollmentScoreTypeFilters::CONCEPT,
        search_type: :by_date_range,
        period: @period
      ).student_enrollments
    end
  end

  def old_values
    @old_values ||= {}

    @conceptual_exams.each do |conceptual_exam|
      # Qualquer um dos três ausente inviabiliza a busca — o fetcher desreferencia os três
      next if conceptual_exam.classroom.nil? || conceptual_exam.student.nil? || conceptual_exam.step.nil?

      @old_values[conceptual_exam.id] ||= OldStepsConceptualValuesFetcher.new(
        conceptual_exam.classroom,
        conceptual_exam.student,
        conceptual_exam.step
      ).fetch
    end

    @old_values.delete_if { |_key, value| value.empty? }
  end
  helper_method :old_values

  def steps_current_classroom
    classroom_steps_fetcher(@classroom || current_user_classroom).steps
  end
  helper_method :steps_current_classroom

  # O lote grava a disciplina do perfil: só entram as turmas em que o professor a leciona.
  # Os dois escopos fazem o mesmo joins, que o Rails junta: professor e disciplina valem para o
  # mesmo vínculo, não para vínculos diferentes da mesma turma
  def classrooms_by_current_profile
    Classroom.by_unity_and_teacher(current_unity, current_teacher_id)
             .by_teacher_discipline(current_user_discipline&.id)
             .by_year(current_school_year)
  end
  helper_method :classrooms_by_current_profile

  def student_exempted_from_discipline?(discipline_id, exempted_disciplines)
    exempted_disciplines.by_discipline(discipline_id)
                        .by_step_number(@conceptual_exams.first.step_number)
                        .any?
  end

  def current_teacher_period
    TeacherPeriodFetcher.new(
      current_teacher.id,
      current_user.current_classroom_id,
      current_user.current_discipline_id
    ).teacher_period
  end

  def adjusted_period
    teacher_period = current_teacher_period
    @period = teacher_period == Periods::FULL.to_i ? nil : teacher_period
  end

  def conceptual_exams_status(conceptual_exams)
    steps = classroom_steps_fetcher(current_user_classroom).steps
    cache_key = base_service.status_cache_key(current_user_classroom, current_teacher.id, steps.size)

    Rails.cache.fetch(cache_key, expires_in: 30.minutes) do
      status = {}

      steps.each do |step|
        builded_conceptual_exams = []

        student_enrollments(step.start_at, step.end_at, current_user_classroom).each do |student_enrollment|
          builded_conceptual_exams << base_service.find_or_initialize_conceptual_exam(
            student_enrollment.student_id,
            step.end_at,
            current_user_classroom,
            current_teacher_id,
            current_user,
            step
          )
        end

        conceptual_exams_by_step = conceptual_exams.where(step_number: step.step_number)

        next if conceptual_exams_by_step.empty?

        conceptual_exams_by_step.each do |conceptual_exam|
          conceptual_exam_value = conceptual_exam.conceptual_exam_values
                                                 .find_or_initialize_by(discipline_id: current_user_discipline.id)

          status[step.step_number] ||= []

          status[step.step_number] << (conceptual_exam.persisted? && conceptual_exam_value.value.present?)
        end

        total_persisted_exams = conceptual_exams_by_step.size
        total_builded_exams = builded_conceptual_exams.compact.size

        if (total_builded_exams > total_persisted_exams && total_persisted_exams != total_builded_exams) ||
           status[step.step_number].include?(false)
          status[step.step_number] = ConceptualExamStatus::INCOMPLETE
        else
          status[step.step_number] = ConceptualExamStatus::COMPLETE
        end
      end

      status
    end
  end

  def require_specific_teacher
    # Administrador pode ter a turma no perfil sem vínculo de professor com ela, e o vínculo
    # sincronizado aceita NULL em allow_absence_by_discipline: os dois casos contam como 0
    allow_absence_by_discipline = current_teacher_discipline_classroom.try(:allow_absence_by_discipline)
    return unless allow_absence_by_discipline.to_i.zero?

    flash[:alert] = t('errors.general.require_specific_teacher')

    redirect_to root_path
  end

  def current_teacher_discipline_classroom
    cache_key = "teacher_discipline_classroom_#{current_entity.id}_#{current_user_classroom.id}_#{current_teacher.id}"

    Rails.cache.fetch(cache_key, expires_in: 30.minutes) do
      TeacherDisciplineClassroom.by_classroom(current_user_classroom)
                                .by_teacher_id(current_teacher.id)
                                .first
    end
  end

  def base_service
    @base_service ||= ConceptualExamsInBatchs::Base.new
  end

  def set_classroom_and_step
    @classroom = Classroom.find_by(id: resource_params[:classroom_id])

    return render_form_with_error(t('conceptual_exams_in_batchs.messages.classroom_not_found')) if @classroom.blank?

    @classroom_steps_fetcher = classroom_steps_fetcher(@classroom)
    @step = @classroom_steps_fetcher.step_by_id(resource_params[:step_id])

    # step_by_id devolve nil quando a turma está sem calendário escolar ou quando o id
    # enviado não pertence às etapas do calendário da turma
    return if @step.present?

    render_form_with_error(t('conceptual_exams_in_batchs.messages.step_not_found'))
  end

  # A data chega de um campo de texto livre: vazia ou impossível, ela vira nil no cast e
  # levanta Date::Error na busca da etapa por data e no SchoolDayChecker
  def require_valid_recorded_at
    return if parsed_recorded_at.present?

    render_form_with_error(I18n.t('errors.messages.not_school_term_day'))
  end

  def parsed_recorded_at
    resource_params[:recorded_at].to_s.to_date
  rescue ArgumentError
    nil
  end

  # A turma do perfil é o valor inicial da tela nova; depois de um envio recusado, o
  # formulário volta com a turma, a etapa e a data que vieram nos parâmetros
  def build_conceptual_exam(classroom_id: current_user_classroom.id, recorded_at: Date.current, step_id: nil)
    ConceptualExam.new(
      unity_id: current_unity.id,
      classroom_id: classroom_id,
      recorded_at: recorded_at,
      step_id: step_id
    ).localized
  end

  def render_form_with_error(message)
    flash.now[:error] = message
    @conceptual_exam = build_conceptual_exam(
      classroom_id: @classroom&.id,
      recorded_at: resource_params[:recorded_at],
      step_id: resource_params[:step_id]
    )

    render :new
  end

  # A feature autoriza a tela e o alcance autoriza a turma que chega no pedido. A turma é a
  # escalar permitida: uma lista no valor cru passaria no exists? com uma turma alcançável e
  # chegaria inteira ao where da exclusão
  def authorize_classroom_change
    authorize ConceptualExam, :update?
    authorize_classroom_reach(resource_params[:classroom_id])
    authorize_profile_discipline_in_classroom(resource_params[:classroom_id])
  end

  # Para o professor, alcançar a turma não basta: o vínculo com ela precisa ser na disciplina do
  # perfil, que é a que o lote grava. Administrador e servidor ficam no alcance do ClassroomReach
  def authorize_profile_discipline_in_classroom(classroom_id)
    return unless current_user.teacher?

    teacher_relation = TeacherRelationFetcher.new(
      teacher_id: current_teacher_id,
      classroom: classroom_id,
      discipline_id: current_user_discipline&.id
    )
    return if teacher_relation.exists_classroom_and_discipline_in_relation?

    raise Pundit::NotAuthorizedError
  end

  # O lote só monta conceitos da disciplina do perfil: outra disciplina no pedido não veio da tela
  def authorize_current_discipline(discipline_ids)
    return if discipline_ids.all? { |discipline_id| discipline_id.to_i == current_user_discipline&.id }

    raise Pundit::NotAuthorizedError
  end

  def values_discipline_ids
    values_attributes = resource_params[:conceptual_exam_values_attributes]
    return [] if values_attributes.blank?

    values_attributes.to_h.values.map { |value_attributes| value_attributes[:discipline_id] }
  end
end
