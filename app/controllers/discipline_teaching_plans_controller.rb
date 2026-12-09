class DisciplineTeachingPlansController < ApplicationController
  include GroupedDisciplines
  include SendsPlutoReport

  has_scope :page, default: 1
  has_scope :per, default: 10

  before_action :require_current_year, if: :current_user_is_employee_or_administrator?
  before_action :require_current_teacher, unless: :current_user_is_employee_or_administrator?
  before_action :require_allow_to_modify_prev_years, only: [:create, :update, :destroy]
  before_action :yearly_term_type_id, only: [:show, :edit, :new]
  before_action :require_current_classroom, only: [:index, :new, :create, :edit, :update]
  before_action :require_current_unity, only: [:index, :show, :new, :create, :edit, :update]
  before_action :require_allows_copy_experience_fields_in_lesson_plans, only: [:new, :edit]

  def index
    normalize_filter_param
    author_type = PlansAuthors::MY_PLANS if params[:filter].blank?
    author_type ||= (params[:filter] || []).delete(:by_author)

    set_options_by_user
    school_term_type
    school_term_type_step

    @discipline_teaching_plans = discipline_teaching_plans_with_filters

    unless current_user.current_role_is_admin_or_employee?
      @discipline_teaching_plans = filter_by_grade_discipline(@discipline_teaching_plans)
    end
    @discipline_teaching_plans = filter_by_author(@discipline_teaching_plans, author_type) if author_type.present?

    authorize @discipline_teaching_plans
  end

  def show
    @discipline_teaching_plan = DisciplineTeachingPlan.find(params[:id]).localized

    authorize @discipline_teaching_plan

    fetch_unities
    set_options_by_user

    respond_with @discipline_teaching_plans do |format|
      format.pdf { send_teaching_plan_pdf }
    end
  end

  def new
    @discipline_teaching_plan = DisciplineTeachingPlan.new.localized
    @discipline_teaching_plan.discipline = current_user_discipline
    @discipline_teaching_plan.build_teaching_plan(
      year: current_school_calendar.year,
      grade: current_grade.first.grade,
      unity: current_unity
    )

    authorize @discipline_teaching_plan

    fetch_unities
    set_options_by_user
    fetch_disciplines_by_grade
  end

  def create
    @discipline_teaching_plan = DisciplineTeachingPlan.new(resource_params).localized
    @discipline_teaching_plan.teaching_plan.teacher = current_teacher
    @discipline_teaching_plan.teaching_plan.content_ids = content_ids
    @discipline_teaching_plan.teaching_plan.objective_ids = objective_ids
    @discipline_teaching_plan.teacher_id = current_teacher_id
    @discipline_teaching_plan.teaching_plan.methodology = ActionController::Base.helpers.sanitize(
      resource_params[:teaching_plan_attributes][:methodology], tags: ['b', 'br', 'i', 'u', 'p']
    )
    @discipline_teaching_plan.teaching_plan.evaluation = ActionController::Base.helpers.sanitize(
      resource_params[:teaching_plan_attributes][:evaluation], tags: ['b',  'br', 'i', 'u', 'p']
    )
    @discipline_teaching_plan.teaching_plan.references = ActionController::Base.helpers.sanitize(
      resource_params[:teaching_plan_attributes][:references], tags: ['b',  'br', 'i', 'u', 'p']
    )

    authorize @discipline_teaching_plan

    if @discipline_teaching_plan.save
      ProductAnalytics.track(
        'plano_de_ensino_salvo',
        acao: 'criado',
        tipo: 'disciplina',
        ano: @discipline_teaching_plan.teaching_plan.year
      )
      respond_with @discipline_teaching_plan, location: discipline_teaching_plans_path
    else
      yearly_term_type_id
      fetch_unities
      set_options_by_user
      fetch_disciplines_by_grade

      render :new
    end
  end

  def edit
    @discipline_teaching_plan = DisciplineTeachingPlan.find(params[:id]).localized

    fetch_unities
    set_options_by_user
    fetch_disciplines_by_grade

    authorize @discipline_teaching_plan
  end

  def update
    @discipline_teaching_plan = DisciplineTeachingPlan.find(params[:id]).localized
    @discipline_teaching_plan.assign_attributes(resource_params.to_h)
    @discipline_teaching_plan.teaching_plan.content_ids = content_ids
    @discipline_teaching_plan.teaching_plan.objective_ids = objective_ids
    @discipline_teaching_plan.teacher_id = current_teacher_id
    @discipline_teaching_plan.current_user = current_user
    @discipline_teaching_plan.teaching_plan.methodology = ActionController::Base.helpers.sanitize(
      resource_params[:teaching_plan_attributes][:methodology], tags: ['b', 'br', 'i', 'u', 'p']
    )
    @discipline_teaching_plan.teaching_plan.evaluation = ActionController::Base.helpers.sanitize(
      resource_params[:teaching_plan_attributes][:evaluation], tags: ['b',  'br', 'i', 'u', 'p']
    )
    @discipline_teaching_plan.teaching_plan.references = ActionController::Base.helpers.sanitize(
      resource_params[:teaching_plan_attributes][:references], tags: ['b',  'br', 'i', 'u', 'p']
    )

    authorize @discipline_teaching_plan

    if @discipline_teaching_plan.save
      ProductAnalytics.track(
        'plano_de_ensino_salvo',
        acao: 'atualizado',
        tipo: 'disciplina',
        ano: @discipline_teaching_plan.teaching_plan.year
      )
      respond_with @discipline_teaching_plan, location: discipline_teaching_plans_path
    else
      yearly_term_type_id
      fetch_unities
      set_options_by_user
      fetch_disciplines_by_grade

      render :edit
    end
  end

  def destroy
    @discipline_teaching_plan = DisciplineTeachingPlan.find(params[:id]).localized

    authorize @discipline_teaching_plan

    @discipline_teaching_plan.destroy

    respond_with @discipline_teaching_plan, location: discipline_teaching_plans_path
  end

  def history
    @discipline_teaching_plan = DisciplineTeachingPlan.find(params[:id])

    authorize @discipline_teaching_plan

    respond_with @discipline_teaching_plan
  end

  def copy
    unless current_user.can_change?(:copy_discipline_teaching_plan)
      flash[:error] = t('discipline_teaching_plans.do.permission')
      return redirect_to :discipline_teaching_plans
    end

    @discipline_teaching_plan = DisciplineTeachingPlan.find(params[:id])
    @copy_discipline_teaching_plan = CopyDisciplineTeachingPlanForm.new(
      discipline_teaching_plan: @discipline_teaching_plan,
      teaching_plan: @discipline_teaching_plan.teaching_plan
    )
  end

  def do_copy
    unless current_user.can_change?(:copy_discipline_teaching_plan)
      flash[:error] = t('discipline_teaching_plans.do.permission')
      return redirect_to :discipline_teaching_plans
    end

    form = params[:copy_discipline_teaching_plan_form]

    @discipline_teaching_plan = DisciplineTeachingPlan.find(form[:id])
    @copy_discipline_teaching_plan = CopyDisciplineTeachingPlanForm.new(
      discipline_teaching_plan: @discipline_teaching_plan,
      teaching_plan: @discipline_teaching_plan.teaching_plan,
      unities_ids: form[:unities_ids],
      grades_ids: form[:grades_ids],
      year: form[:year]
    )

    unless @copy_discipline_teaching_plan.valid?
      return render :copy
    end

    CopyDisciplineTeachingPlanWorker.perform_in(
      1.second,
      current_entity.id,
      current_user.id,
      form[:id],
      form[:year],
      form[:unities_ids].split(','),
      form[:grades_ids].split(',')
    )

    flash[:success] = t('discipline_teaching_plans.do_copy.copying')

    # A cópia roda no worker enfileirado acima: o evento marca o pedido, e a cópia pode falhar depois
    ProductAnalytics.track(
      'plano_de_ensino_salvo',
      acao: 'copiado',
      tipo: 'disciplina',
      ano: form[:year].presence&.to_i
    )

    redirect_to :discipline_teaching_plans
  end

  private

  # A impressão é pedida como .pdf, mas o relatório é montado a partir da view HTML.
  def send_teaching_plan_pdf
    self.formats = [:html]
    @report_data = DisciplineTeachingPlanPdfData.call(
      entity_configuration: current_entity_configuration,
      discipline_teaching_plan: @discipline_teaching_plan
    )

    return if send_pluto_report(t('routes.discipline_teaching_plans'), layout: false, action: :print_report,
                                                                       error_context: print_error_context)

    redirect_to discipline_teaching_plans_path, alert: flash.now[:alert]
  end

  def print_error_context
    {
      discipline_teaching_plan_id: @discipline_teaching_plan.id,
      teaching_plan_id: @discipline_teaching_plan.teaching_plan_id
    }
  end

  def filter_by_grade_discipline(plans)
    plans.by_grade(@grades.map(&:id)).by_discipline(@disciplines.map(&:id))
  end

  def filter_by_author(plans, author_type)
    params[:filter][:by_author] = author_type

    plans.by_author(author_type, current_teacher)
  end

  def content_ids
    param_content_ids = params[:discipline_teaching_plan][:teaching_plan_attributes][:content_ids] || []
    content_descriptions = params[:discipline_teaching_plan][:teaching_plan_attributes][:content_descriptions] || []

    @discipline_teaching_plan.teaching_plan.contents_created_at_position = {}

    param_content_ids.each_with_index do |content_id, index|
      @discipline_teaching_plan.teaching_plan.contents_created_at_position[content_id.to_i] = index
    end

    new_contents_ids = content_descriptions.each_with_index.map { |description, index|
      content = Content.find_or_create_by_description!(description)
      @discipline_teaching_plan.teaching_plan.contents_created_at_position[content.id] =
        param_content_ids.size + index

      content.id
    }

    @ordered_content_ids = param_content_ids + new_contents_ids
  end

  def objective_ids
    param_objective_ids = params[:discipline_teaching_plan][:teaching_plan_attributes][:objective_ids] || []
    objective_descriptions =
      params[:discipline_teaching_plan][:teaching_plan_attributes][:objective_descriptions] || []

    @discipline_teaching_plan.teaching_plan.objectives_created_at_position = {}

    param_objective_ids.each_with_index do |objective_id, index|
      @discipline_teaching_plan.teaching_plan.objectives_created_at_position[objective_id.to_i] = index
    end

    new_objectives_ids = objective_descriptions.each_with_index.map { |description, index|
      objective = Objective.find_or_create_by!(description: description)
      @discipline_teaching_plan.teaching_plan.objectives_created_at_position[objective.id] =
        param_objective_ids.size + index

      objective.id
    }

    @ordered_objective_ids = param_objective_ids + new_objectives_ids
  end

  def resource_params
    params.require(:discipline_teaching_plan).permit(
      :discipline_id,
      :thematic_unit,
      teaching_plan_attributes: [
        :id,
        :year,
        :unity_id,
        :grade_id,
        :school_term_type_id,
        :school_term_type_step_id,
        :content,
        :methodology,
        :evaluation,
        :references,
        :teacher_id,
        :opinion,
        :validated,
        teaching_plan_attachments_attributes: [
          :id,
          :attachment,
          :_destroy
        ]
      ]
    )
  end

  def contents
    @contents = []

    return @contents if @discipline_teaching_plan.teaching_plan.content_ids.blank?

    @contents = if @ordered_content_ids.present?
      Content.find_and_order_by_id_sequence(@ordered_content_ids)
    else
      @discipline_teaching_plan.teaching_plan.contents_ordered
    end

    @contents = @contents.each { |content| content.is_editable = true }.uniq
  end
  helper_method :contents

  def objectives
    @objectives = []

    return @objectives if @discipline_teaching_plan.teaching_plan.objective_ids.blank?

    @objectives = if @ordered_objective_ids.present?
      Objective.find_and_order_by_id_sequence(@ordered_objective_ids)
    else
      @discipline_teaching_plan.teaching_plan.objectives_ordered
    end

    @objectives = @objectives.each { |objective| objective.is_editable = true }.uniq
  end
  helper_method :objectives

  def fetch_unities
    @unities ||= Unity.by_teacher(current_teacher).ordered
  end

  def fetch_grades
    @grades ||= Grade.by_unity(current_unity).by_year(current_school_year).ordered
  end

  def fetch_disciplines
    @disciplines = Discipline.where(id: current_user_discipline).ordered
  end

  def yearly_term_type_id
    @yearly_term_type_id ||= SchoolTermType.find_by(description: 'Anual').id
  end

  def require_allows_copy_experience_fields_in_lesson_plans
    @allows_copy_experience_fields_in_lesson_plans ||=
      GeneralConfiguration.current.allows_copy_experience_fields_in_lesson_plans
  end

  def current_grade
    @current_user_grade ||= ClassroomsGrade.by_classroom_id(current_user_classroom.id)
  end

  def set_options_by_user
    if current_user.current_role_is_admin_or_employee?
      fetch_grades
      fetch_disciplines
    else
      fetch_linked_by_teacher
    end
  end

  def fetch_linked_by_teacher
    @fetch_linked_by_teacher ||= TeacherClassroomAndDisciplineFetcher.fetch!(
      current_teacher.id, current_unity, current_school_year
    )
    @disciplines ||= exclude_non_grouper_disciplines(@fetch_linked_by_teacher[:disciplines])
    @grades ||= @fetch_linked_by_teacher[:classroom_grades].map(&:grade).uniq
  end

  def fetch_discipline_teaching_plans(discipline_ids)
    disciplines = discipline_ids.presence ? discipline_ids : @disciplines.map(&:id)

    apply_scopes(DisciplineTeachingPlan
      .includes(:discipline, teaching_plan:
        [:unity, :grade, :teaching_plan_attachments, :teacher, :school_term_type, :school_term_type_step])
      .by_discipline(disciplines)
      .by_unity(current_unity)
      .by_year(current_school_year)
      .order_by_grades
      .order('teaching_plans.school_term_type_step_id'))
  end

  def school_term_type
    @school_term_type ||= SchoolTermType.to_select2(
      current_user.current_school_year,
      current_user.current_unity_id
    ).to_json
  end

  def school_term_type_step
    @school_term_type_step ||= SchoolTermTypeStep.to_select2(
      current_user.current_school_year,
      current_user.current_unity_id
    ).to_json
  end

  def fetch_disciplines_by_grade
    return if current_user.current_role_is_admin_or_employee?

    @disciplines = @disciplines.by_grade(current_grade.first.grade_id).not_descriptor
  end

  def discipline_teaching_plans_with_filters
    params[:filter][:by_grade] ||= current_user_classroom.grades.first.id
    params[:filter][:by_discipline] ||= current_user_discipline.id

    @discipline_teaching_plans = fetch_discipline_teaching_plans(params[:filter][:by_discipline])
  end
end
