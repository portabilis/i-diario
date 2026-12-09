class AvaliationsController < ApplicationController
  include GrouperAreaDisciplines

  has_scope :page, default: 1, only: [:index]
  has_scope :per, default: 10, only: [:index]

  respond_to :html, :js, :json

  before_action :require_current_classroom
  before_action :require_current_unity
  before_action :require_current_teacher, except: [:search]
  before_action :set_number_of_classes, only: [
    :new, :create, :edit, :update, :multiple_classrooms, :create_multiple_classrooms
  ]
  before_action :set_allow_automatic_avaliation_recovery, only: [
    :new, :create, :edit, :update, :multiple_classrooms, :create_multiple_classrooms
  ]
  before_action :require_allow_to_modify_prev_years, only: [
    :create, :update, :destroy, :create_multiple_classrooms
  ]

  def index
    set_options_by_user
    set_filters
    fetch_avaliations_by_user

    authorize @avaliations
    respond_with @avaliations
  end

  def new
    return if test_settings_redirect
    return if score_types_redirect
    return if not_allow_numerical_exam

    fetch_linked_by_teacher unless current_user.current_role_is_admin_or_employee?
    grades
    @avaliation = resource
    @avaliation.school_calendar = current_school_calendar
    @avaliation.classroom = current_user_classroom
    @avaliation.discipline = current_user_posting_discipline
    @avaliation.test_date = Time.zone.today
    @avaliation.should_create_recovery = @allow_automatic_avaliation_recovery

    fetch_disciplines_by_classroom

    authorize resource
  end

  def multiple_classrooms
    return if test_settings_redirect
    return if score_types_redirect
    return if not_allow_numerical_exam

    fetch_linked_by_teacher unless current_user.current_role_is_admin_or_employee?

    disciplines_for_multiple_classrooms
    set_avaliation_multiple_creator_by_user

    authorize Avaliation.new

    test_settings
  end

  def set_avaliation_multiple_creator_by_user
    @avaliation_multiple_creator_form = AvaliationMultipleCreatorForm.new.localized
    @avaliation_multiple_creator_form.school_calendar_id = current_school_calendar.id
    @avaliation_multiple_creator_form.discipline_id = current_user_posting_discipline&.id
    @avaliation_multiple_creator_form.unity_id = current_unity.id
    @avaliation_multiple_creator_form.load_avaliations!(current_teacher.id, current_school_calendar.year)

    return unless @allow_automatic_avaliation_recovery

    @avaliation_multiple_creator_form.avaliations.each do |avaliation|
      avaliation.should_create_recovery = true
    end
  end

  def create_multiple_classrooms
    authorize Avaliation.new
    params_avaliation_multiple = params[:avaliation_multiple_creator_form].to_unsafe_h

    @avaliation_multiple_creator_form = AvaliationMultipleCreatorForm.new(
      params_avaliation_multiple.merge(teacher_id: current_teacher_id)
    )

    if @force_recovery_creation
      @avaliation_multiple_creator_form.avaliations.each do |avaliation|
        avaliation.should_create_recovery = true
      end
    end

    if @avaliation_multiple_creator_form.save
      ProductAnalytics.track(
        'avaliacao_cadastrada',
        acao: 'criado',
        disciplina_id: params_avaliation_multiple['discipline_id'].presence&.to_i,
        multiplas_turmas: true
      )
      has_recovery_flag = @avaliation_multiple_creator_form.avaliations.any? { |a|
        a.include && a.persisted? && a.should_create_recovery
      }

      flash[:warning] = t('avaliation.recovery_pending_notice') if has_recovery_flag

      respond_with @avaliation_multiple_creator_form, location: avaliations_path
    else
      test_settings
      disciplines_for_multiple_classrooms
      @avaliation_multiple_creator_form.dismiss_description_length_error

      render :multiple_classrooms
    end
  end

  def create
    resource.localized.assign_attributes(resource_params)
    resource.should_create_recovery = true if @force_recovery_creation
    resource.school_calendar = current_school_calendar
    resource.teacher_id = current_teacher_id

    authorize resource
    if resource.save
      ProductAnalytics.track(
        'avaliacao_cadastrada',
        acao: 'criado',
        turma_id: resource.classroom_id,
        disciplina_id: resource.discipline_id,
        multiplas_turmas: false
      )
      respond_to_save
    else
      @avaliation = resource
      @avaliation.dismiss_description_length_error

      if current_user.current_role_is_admin_or_employee?
        grades
      else
        fetch_linked_by_teacher
      end
      fetch_disciplines_by_classroom
      test_settings

      render :new
    end
  end

  def edit
    @avaliation = resource
    fetch_edit_form_options

    authorize @avaliation
  end

  def update
    @avaliation = resource

    # grade_ids= numa avaliacao ja gravada regrava avaliations_grades na hora da atribuicao, antes
    # do save: a lista vazia fica fora da atribuicao para a avaliacao nao perder as series gravadas.
    avaliation_params = resource_params
    grades_blank = avaliation_params[:grade_ids].empty?
    avaliation_params = avaliation_params.except(:grade_ids) if grades_blank

    @avaliation.localized.assign_attributes(avaliation_params)
    @avaliation.should_create_recovery = true if @force_recovery_creation
    @avaliation.teacher_id = current_teacher_id
    @avaliation.current_user = current_user

    authorize @avaliation

    if grades_blank
      flash.now[:error] = 'Série não pode ficar em branco'
      fetch_edit_form_options

      return render :edit
    end

    if resource.save
      create_recovery_if_needed
      ProductAnalytics.track(
        'avaliacao_cadastrada',
        acao: 'atualizado',
        turma_id: resource.classroom_id,
        disciplina_id: resource.discipline_id,
        multiplas_turmas: false
      )
      respond_to_save
    else
      @avaliation.dismiss_description_length_error
      fetch_edit_form_options

      render :edit
    end
  end

  def destroy
    authorize resource
    resource_name = 'Avaliação numérica'

    message = if resource.destroy
                { notice: t('flash.female.destroy.notice', resource_name: resource_name) }
              else
                { alert: t('flash.avaliations.destroy.alert', resource_name: resource_name, reason: destroy_reason) }
              end

    redirect_to avaliations_path, message
  end

  def history
    @avaliation = Avaliation.find(params[:id])

    authorize @avaliation

    respond_with @avaliation
  end

  def search
    @avaliations = apply_scopes(Avaliation).ordered

    render json: @avaliations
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

  def show
    render json: resource
  end

  def set_type_score_for_discipline
    return if params[:classroom_id].blank? && params[:discipline_id].blank?

    classroom = Classroom.find(params[:classroom_id])
    discipline = Discipline.find(params[:discipline_id])

    score_types = []

    classroom.classrooms_grades.each do |classroom_grade|
      exam_rule = classroom_grade.exam_rule

      next if exam_rule.blank?

      differentiated_exam_rule = exam_rule.differentiated_exam_rule

      if differentiated_exam_rule.blank? || !classroom_grade.classroom.has_differentiated_students?
        score_types << discipline_score_type_by_exam_rule(exam_rule, classroom_grade.classroom, discipline)
      end

      score_types << discipline_score_type_by_exam_rule(differentiated_exam_rule, classroom_grade.classroom, discipline)
    end

    available_score_types = score_types.uniq

    render json: true if available_score_types.any? { |discipline_score_type| discipline_score_type == ScoreTypes::NUMERIC }
  end

  def discipline_score_type_by_exam_rule(exam_rule, classroom, discipline)
    return if exam_rule.blank?
    return unless (score_type = exam_rule.score_type)
    return if score_type == ScoreTypes::DONT_USE
    return score_type if [ScoreTypes::NUMERIC, ScoreTypes::CONCEPT].include?(score_type)

    TeacherDisciplineClassroom.find_by(
      classroom: classroom,
      teacher: current_teacher,
      discipline: discipline
    ).score_type
  end

  def set_avaliation_setting
    return if params[:classroom_id].blank?

    classroom = Classroom.find(params[:classroom_id])

    year_test_setting = TestSetting.where(year: classroom.year)

    test_settings ||= general_by_school_test_setting(year_test_setting) ||
      general_test_setting(year_test_setting) ||
      by_school_term_test_setting(year_test_setting)

    test_setting_tests = TestSettingTest.where(test_setting: test_settings)

    render json: test_setting_tests
  end

  def set_grades_by_classrooms
    return if params[:classroom_id].blank?

    classroom = Classroom.find(params[:classroom_id])

    grades = classroom.grades.ordered

    render json: grades
  end

  def check_if_allow_numeric_exam
    return if params[:classroom_id].blank?

    classroom = Classroom.find(params[:classroom_id])

    grades_by_numerical_exam = classroom.classrooms_grades
      .by_score_type([ScoreTypes::NUMERIC, ScoreTypes::NUMERIC_AND_CONCEPT])
      .map(&:grade)

    render json: true if grades_by_numerical_exam.present?
  end

  private

  def destroy_reason
    return t('flash.avaliations.destroy_reasons.has_recovery') if resource.avaliation_recovery_diary_record.present?
    return t('flash.avaliations.destroy_reasons.out_of_posting_period') if resource.errors[:test_date].present?

    t('flash.avaliations.destroy_reasons.has_daily_notes')
  end

  def school_calendar_step_for_classroom(classroom_id)
    if current_school_calendar.classrooms.exists?(classroom_id: classroom_id)
      :by_school_calendar_classroom_step
    else
      :by_school_calendar_step
    end
  end

  def fetch_avaliations_by_user
    current_unity_id = current_unity.id if current_unity
    avaliations = Avaliation
                  .includes(:classroom, :discipline, :test_setting_test, :school_calendar)
                  .by_unity_id(current_unity_id)
                  .teacher_avaliations(
                    current_teacher.id,
                    @classrooms.map(&:id),
                    @disciplines.map(&:id)
                  )
                  .order_by_classroom
                  .ordered
                  .distinct

    @avaliations = apply_scopes(avaliations, filter_params_expanding_grouper)

    @steps = SchoolCalendarDecorator.current_steps_for_select2_by_classrooms(
      current_school_calendar,
      classrooms_for_steps_filter
    )
  end

  def fetch_linked_by_teacher
    @fetch_linked_by_teacher ||= TeacherClassroomAndDisciplineFetcher.fetch!(
      current_teacher.id, current_unity, current_school_year
    )
    @classrooms ||= @fetch_linked_by_teacher[:classrooms].by_score_type([
                                                                          ScoreTypes::NUMERIC,
                                                                          ScoreTypes::NUMERIC_AND_CONCEPT
                                                                        ])
    @disciplines = @fetch_linked_by_teacher[:disciplines].by_score_type(ScoreTypes::NUMERIC)
    @classroom_grades = @fetch_linked_by_teacher[:classroom_grades]
    @grades = @classroom_grades.map(&:grade).uniq
  end

  def respond_to_save
    if params[:commit] == I18n.t('avaliations.form.save_and_edit_daily_notes')
      @daily_note = DailyNote.find_or_initialize_by(avaliation_id: resource.id)
      @daily_note.save if @daily_note.new_record?

      if @daily_note.persisted?
        set_recovery_flash
        redirect_to edit_daily_note_path(@daily_note)
      else
        render 'daily_notes/new'
      end
    else
      set_recovery_flash
      respond_with resource, location: avaliations_path
    end
  end

  def set_recovery_flash
    return unless resource.should_create_recovery

    if @recovery_created
      flash[:notice] = t('daily_notes.recovery_created_notice')
    elsif resource.avaliation_recovery_diary_record.present?
      flash[:warning] = t('avaliation.recovery_already_exists_notice')
    else
      flash[:warning] = t('avaliation.recovery_pending_notice')
    end
  end

  def create_recovery_if_needed
    return unless resource.should_create_recovery
    return unless resource.avaliation_recovery_diary_record.blank?

    daily_note = resource.daily_notes.joins(:students).first
    return unless daily_note

    @recovery_created = CreateAvaliationRecoveryService.new(
      resource, teacher_id: current_teacher_id, daily_note: daily_note
    ).call
  end

  def disciplines_for_multiple_classrooms
    if current_user.current_role_is_admin_or_employee?
      return @disciplines ||= Discipline.by_unity_id(current_unity.id, current_school_year)
                                        .by_teacher_id(current_teacher.id, current_school_year)
                                        .not_grouper
                                        .ordered

    end

    fetch_linked_by_teacher
    @disciplines = @disciplines.not_grouper
  end

  def classrooms_for_multiple_classrooms
    return [] if @avaliation_multiple_creator_form.discipline_id.blank?

    @classrooms_for_multiple_classrooms ||= Classroom.by_unity_id(current_unity.id)
      .by_teacher_id(current_teacher.id)
      .by_teacher_discipline(
        @avaliation_multiple_creator_form.discipline_id
      ).ordered
  end
  helper_method :classrooms_for_multiple_classrooms

  def set_number_of_classes
    @number_of_classes = current_school_calendar.number_of_classes
  end

  def set_allow_automatic_avaliation_recovery
    @allow_automatic_avaliation_recovery = GeneralConfiguration.current.allow_automatic_avaliation_recovery
    # Professores não podem desabilitar a criação automática de recuperação
    @force_recovery_creation = @allow_automatic_avaliation_recovery && current_user.teacher?
  end

  def resource
    @resource ||= case params[:action]
                  when 'new', 'create'
                    Avaliation.new
                  when 'edit', 'update', 'destroy', 'show'
                    Avaliation.find(params[:id])
                  end
  end

  def resource_params
    parameters = params.require(:avaliation).permit(
      :test_setting_id,
      :classroom_id,
      :discipline_id,
      :test_date,
      :description,
      :test_setting_test_id,
      :weight,
      :observations,
      :grade_ids,
      :should_create_recovery
    )

    parameters[:grade_ids] = parameters[:grade_ids].split(',')

    parameters
  end

  def interpolation_options
    if action_name == 'destroy'
      reasons = []

      if resource.errors[:test_date].include?(t('errors.messages.not_allowed_to_post_in_date'))
        reasons << t('errors.messages.not_allowed_to_post_in_date')
      end

      reasons << t('avaliation.grades_avoid_destroy') unless resource.grades_allow_destroy
      reasons << t('avaliation.recovery_avoid_destroy') unless resource.recovery_allow_destroy

      { reason: reasons.join(' e ') }
    elsif ['create', 'create_multiple_classrooms'].include?(action_name)
      classrooms = if resource
                     [resource.classroom.description]
                   else
                     classroom_records = params[:avaliation_multiple_creator_form][:avaliations_attributes].values
                     included = classroom_records.select { |classroom_record| classroom_record['include'] == '1' }
                     included.map { |included_record| Classroom.find(included_record['classroom_id']).description }
                   end

      { resource_name: I18n.t('activerecord.models.avaliation.one'), classrooms: classrooms.join(', ') }
    end
  end

  def test_settings_redirect
    !test_setting? && redirect_to(avaliations_path)
  end

  def test_setting?
    return true if test_settings.present?

    flash[:error] = t('errors.avaliations.require_setting')

    false if current_user.current_role_is_admin_or_employee?
  end

  def test_settings
    classroom = @avaliation&.classroom || current_user_classroom
    return unless (year_test_setting = TestSetting.where(year: classroom.year))

    @test_settings ||= general_by_school_test_setting(year_test_setting, classroom) ||
      general_test_setting(year_test_setting) ||
      by_school_term_test_setting(year_test_setting) ||
      []
  end

  def general_by_school_test_setting(year_test_setting, classroom = nil)
    classroom ||= classroom || current_user_classroom

    year_test_setting.where(exam_setting_type: ExamSettingTypes::GENERAL_BY_SCHOOL)
      .by_unities(classroom.unity)
      .where(
        "grades && ARRAY[?]::integer[] OR grades = '{}'",
        classroom.grade_ids
      )
        .presence
  end

  def general_test_setting(year_test_setting)
    year_test_setting.where(exam_setting_type: ExamSettingTypes::GENERAL).presence
  end

  def by_school_term_test_setting(year_test_setting)
    year_test_setting.where(exam_setting_type: ExamSettingTypes::BY_SCHOOL_TERM)
      .order(:school_term_type_step_id)
      .presence
  end

  def score_types_redirect
    available_score_types = (teacher_differentiated_discipline_score_types + teacher_discipline_score_types).uniq

    return if available_score_types.any? { |discipline_score_type| discipline_score_type == ScoreTypes::NUMERIC }

    if current_user.current_role_is_admin_or_employee?
      redirect_to avaliations_path, alert: t('avaliation.numeric_exam_absence')
    else
      flash.now[:alert] = t('avaliation.numeric_exam_absence')
      return false
    end
  end

  def not_allow_numerical_exam
    grades_by_numerical_exam = current_user.classroom
                                           .classrooms_grades
                                           .by_score_type([ScoreTypes::NUMERIC, ScoreTypes::NUMERIC_AND_CONCEPT])
                                           .map(&:grade)

    return if grades_by_numerical_exam.present?

    if current_user.current_role_is_admin_or_employee?
      redirect_to avaliations_path, alert: t('avaliation.grades_not_allow_numeric_exam')
    else
      flash.now[:alert] = t('avaliation.grades_not_allow_numeric_exam')
      return false
    end
  end

  # Listas que o formulario de edicao desenha: o select de Serie parte de @grades e os campos de
  # Turma e Disciplina usam as listas do professor, entao todo caminho que reabre o formulario
  # (edit, serie em branco e falha do save) precisa monta-las antes do render.
  def fetch_edit_form_options
    fetch_linked_by_teacher unless current_user.current_role_is_admin_or_employee?
    @grades = @avaliation.grades
    fetch_disciplines_by_classroom
    test_settings
  end

  def fetch_disciplines_by_classroom
    return if current_user.current_role_is_admin_or_employee?

    classroom_id = (@avaliation.classroom || current_user_classroom).id

    @disciplines = @disciplines.by_classroom_id(classroom_id).not_grouper
    @grades = @classroom_grades.by_classroom_id(classroom_id).map(&:grade).uniq
  end

  def grades
    @grades = current_user_classroom
                .classrooms_grades
                .by_score_type([ScoreTypes::NUMERIC, ScoreTypes::NUMERIC_AND_CONCEPT])
                .map(&:grade)
  end

  def set_options_by_user
    return fetch_linked_by_teacher unless current_user.current_role_is_admin_or_employee?

    @classrooms = [current_user_classroom]
    @disciplines = current_user_disciplines_expanding_grouper
  end

  def set_filters
    normalize_filter_param
    set_default_filter_params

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

  def set_default_filter_params
    return set_default_filter_for_admin_or_employee if current_user.current_role_is_admin_or_employee?

    classroom_id = current_user_classroom&.id
    discipline_id = current_user_discipline&.id
    classroom_in_list = @classrooms.any? { |c| c.id == classroom_id }
    discipline_in_list = @disciplines.any? { |d| d.id == discipline_id }

    if classroom_in_list && discipline_in_list
      params[:filter][:by_classroom_id] ||= classroom_id
      params[:filter][:by_discipline_id] ||= discipline_id
    else
      flash.now[:alert] = t('avaliation.grades_not_allow_numeric_exam') unless classroom_in_list
    end
  end

  def set_default_filter_for_admin_or_employee
    params[:filter][:by_classroom_id] ||= current_user_classroom.id
    params[:filter][:by_discipline_id] ||= current_user_discipline.id
  end

  def classrooms_for_steps_filter
    filtered_classroom_id = params.dig(:filter, :by_classroom_id)
    classroom = @classrooms.find { |c| c.id == filtered_classroom_id.to_i }
    classroom ? [classroom] : @classrooms
  end
end
