# Cria o professor usado pelos cenários E2E das telas do professor, com o lançamento de avaliação
# conceitual que os cenários dessa tela leem.
#
# A sessão do E2E abre a listagem e o lançamento em lote pelo perfil do professor: o vínculo
# precisa liberar faltas por componente, o lançamento em lote só monta a disciplina do perfil e
# a edição mostra como faltante a disciplina da série que o lançamento ainda não tem. Por isso
# o lançamento é semeado com conceito só na segunda disciplina do calendário.
class E2eTeacherSeeder
  Error = Class.new(StandardError)

  TEACHER_API_CODE = 'e2e-teacher'.freeze
  TEACHER_NAME = 'Professor do E2E'.freeze
  ROLE_NAME = 'Professor(a) do E2E'.freeze
  # Liberam o lançamento fora da data e o ano letivo encerrado: com elas o professor do E2E aceitaria
  # o que um professor comum recusa.
  RULE_BYPASS_FEATURES = [
    Features::IEDUCAR_API_EXAM_POSTING_WITHOUT_RESTRICTIONS,
    Features::CHANGE_SCHOOL_YEAR
  ].freeze
  CONCEPTUAL_SCORE_TYPES = [ScoreTypes::CONCEPT, ScoreTypes::NUMERIC_AND_CONCEPT].freeze

  def initialize(options)
    @entity_domain = options.fetch('ENTITY_DOMAIN')
    @email = options.fetch('E2E_TEACHER_EMAIL')
    @password = options.fetch('E2E_USER_PASSWORD')
  end

  def seed
    raise Error, 'e2e:seed só roda em development e test' unless Rails.env.development? || Rails.env.test?

    Entity.find_by!(domain: @entity_domain).using_connection do
      ActiveRecord::Base.transaction { seed_records }
    end
  end

  private

  def seed_records
    choose_classroom

    teacher = seed_teacher
    user = seed_user(teacher)
    user_role = seed_user_role(user, seed_role(user))

    seed_links(teacher)
    seed_profile(user, user_role)
    seed_conceptual_exam(user)

    @classroom
  end

  def choose_classroom
    return if classrooms_with_conceptual_rule.any? { |classroom| load_context(classroom) }

    raise Error, 'nenhuma turma com regra de avaliação conceitual tem etapa, dia letivo, matrícula ' \
                 'e dois componentes curriculares no calendário'
  end

  def load_context(classroom)
    classroom_grade = conceptual_classroom_grade_for(classroom)
    step = step_for(classroom)
    recorded_at = step && recorded_at_for(classroom, step)
    enrollment = recorded_at && enrollment_for(classroom_grade, recorded_at)
    disciplines = step && conceptual_disciplines_for(classroom_grade, step)

    return false unless context_complete?(step, recorded_at, enrollment, disciplines)

    assign_context(classroom, step, recorded_at, enrollment, disciplines)
  end

  def context_complete?(step, recorded_at, enrollment, disciplines)
    step.present? && recorded_at.present? && enrollment.present? && disciplines.size >= 2
  end

  def assign_context(classroom, step, recorded_at, enrollment, disciplines)
    @classroom = classroom
    @step = step
    @recorded_at = recorded_at
    @enrollment = enrollment
    @disciplines = disciplines

    true
  end

  def classrooms_with_conceptual_rule
    Classroom.joins(classrooms_grades: :exam_rule)
             .where(exam_rules: { score_type: ScoreTypes::CONCEPT })
             .order(year: :desc, unity_id: :asc, id: :asc)
             .distinct
  end

  # No recesso entre etapas nenhuma contém hoje, e a etapa seguinte ainda não tem dia letivo até hoje:
  # vale a mais recente que já começou.
  def step_for(classroom)
    fetcher = StepsFetcher.new(classroom)

    fetcher.step_by_date(Date.current) || fetcher.steps.to_a.select { |step| step.start_at <= Date.current }.last
  end

  # A data do lançamento é o dia letivo mais recente da etapa até hoje, para que a etapa esteja
  # aberta para lançamento e o formulário aceite o reenvio.
  def recorded_at_for(classroom, step)
    school_calendar = step.school_calendar
    grade_ids = classroom.grade_ids

    (step.start_at..[step.end_at, Date.current].min).to_a.reverse.find do |date|
      grade_ids.all? { |grade_id| school_calendar.school_day?(date, grade_id, classroom.id, nil) }
    end
  end

  # O aluno precisa passar pelas validações do lançamento conceitual: matrícula na série conceitual da
  # turma, regra diferenciada também conceitual e fora da busca ativa na data.
  def enrollment_for(classroom_grade, recorded_at)
    StudentEnrollment.includes(:student)
                     .by_classroom(classroom_grade.classroom_id)
                     .by_date(recorded_at)
                     .where(student_enrollment_classrooms: { classrooms_grade_id: classroom_grade.id })
                     .order(:id)
                     .find { |enrollment| eligible_enrollment?(enrollment, classroom_grade, recorded_at) }
  end

  def eligible_enrollment?(enrollment, classroom_grade, recorded_at)
    return false if ActiveSearch.new.in_active_search?(enrollment.id, recorded_at)
    return true unless enrollment.student.uses_differentiated_exam_rule

    differentiated_exam_rule = classroom_grade.exam_rule.differentiated_exam_rule

    differentiated_exam_rule.blank? || CONCEPTUAL_SCORE_TYPES.include?(differentiated_exam_rule.score_type)
  end

  def conceptual_disciplines_for(classroom_grade, step)
    rows = SchoolCalendarDisciplineGrade.where(school_calendar: step.school_calendar, grade: classroom_grade.grade)
                                        .order(:discipline_id)
                                        .pluck(:discipline_id, :steps)

    discipline_ids = rows.select { |_discipline_id, steps| steps.nil? || steps.include?(step.step_number.to_s) }

    Discipline.where(id: discipline_ids.map(&:first).uniq.first(2)).order(:id).to_a
  end

  def seed_teacher
    teacher = Teacher.with_discarded.find_or_initialize_by(api_code: TEACHER_API_CODE)
    teacher.assign_attributes(name: TEACHER_NAME, active: true, discarded_at: nil)
    teacher.save!

    teacher
  end

  def seed_user(teacher)
    user = User.find_or_initialize_by(email: @email)
    user.assign_attributes(user_attributes(teacher))
    # Trocar a senha a cada execução derruba a sessão aberta do professor: o Devise guarda parte do
    # `encrypted_password` na sessão, e ele muda quando a senha é regravada.
    user.assign_attributes(password_attributes) unless user.persisted? && user.valid_password?(@password)
    user.save!

    user
  end

  # As duas datas evitam o bloqueio por inatividade e a troca de senha forçada quando a entidade
  # configura prazo.
  def user_attributes(teacher)
    {
      first_name: 'Professor',
      last_name: 'do E2E',
      teacher: teacher,
      kind: RoleKind::EMPLOYEE,
      status: UserStatus::ACTIVE,
      failed_attempts: 0,
      locked_at: nil,
      last_activity_at: Date.current,
      last_password_change: Date.current
    }
  end

  def password_attributes
    { password: @password, password_confirmation: @password }
  end

  # O papel é próprio porque as permissões do professor do E2E são por papel, e os papéis da base
  # também são usados por usuários reais.
  def seed_role(user)
    role = Role.find_or_initialize_by(name: ROLE_NAME)
    role.assign_attributes(access_level: AccessLevel::TEACHER, author: user)
    role.save!

    teacher_features.each do |feature|
      role.permissions.find_or_initialize_by(feature: feature).update!(permission: Permissions::CHANGE)
    end

    role
  end

  # A lista do nível professor é lida a cada execução porque um decorator em `app/decorators/` pode
  # acrescentar features a ela; as que não são de `Features` (início, conta, painel) não têm permissão.
  def teacher_features
    (FeaturesAccessLevels.teacher_features.map(&:to_s) & Features.list) - RULE_BYPASS_FEATURES
  end

  def seed_user_role(user, role)
    UserRole.find_or_create_by!(user: user, role: role, unity: @classroom.unity)
  end

  def seed_links(teacher)
    @disciplines.each { |discipline| seed_link(teacher, discipline) }
  end

  # O default scope esconde vínculo inativo ou descartado, e rodar o seed de novo precisa devolvê-lo
  # ao estado inicial em vez de duplicá-lo.
  def seed_link(teacher, discipline)
    link = TeacherDisciplineClassroom.unscoped.find_or_initialize_by(
      teacher: teacher,
      classroom: @classroom,
      discipline: discipline,
      year: @classroom.year
    )
    link.assign_attributes(link_attributes(teacher, discipline))
    link.save!
  end

  def link_attributes(teacher, discipline)
    {
      grade_id: conceptual_classroom_grade.grade_id,
      api_code: TEACHER_API_CODE,
      teacher_api_code: teacher.api_code,
      discipline_api_code: discipline.api_code,
      classroom_api_code: @classroom.api_code,
      allow_absence_by_discipline: 1,
      active: true,
      discarded_at: nil
    }
  end

  def seed_profile(user, user_role)
    discipline = @disciplines.first

    user.update!(
      current_user_role_id: user_role.id,
      current_unity_id: @classroom.unity_id,
      current_classroom_id: @classroom.id,
      current_discipline_id: discipline.id,
      current_knowledge_area_id: discipline.knowledge_area_id,
      current_school_year: @classroom.year,
      assumed_teacher_id: user.teacher_id
    )
  end

  def seed_conceptual_exam(user)
    exam = ConceptualExam.with_discarded.find_or_initialize_by(
      classroom_id: @classroom.id,
      student_id: @enrollment.student_id,
      step_number: @step.step_number
    )
    exam.assign_attributes(exam_attributes(user))
    # `ColumnsLockable` confere as colunas travadas contra o usuário que salva, e sem usuário a
    # validação estoura no reenvio do seed; o professor semeado é quem responde pelo lançamento.
    exam.current_user = user
    exam.conceptual_exam_values_attributes = conceptual_exam_values_attributes(exam)
    exam.save!
  end

  def exam_attributes(user)
    {
      recorded_at: @recorded_at,
      unity_id: @classroom.unity_id,
      step_id: @step.id,
      teacher_id: user.teacher_id,
      discarded_at: nil
    }
  end

  # O valor fica só na segunda disciplina: a primeira é a do perfil, e a etapa sem conceito dela
  # é o que a listagem em lote mostra como incompleta e a edição mostra como disciplina faltante.
  # O lançamento anterior é reescrito, para que rodar o seed de novo devolva o estado inicial.
  def conceptual_exam_values_attributes(exam)
    existing_values = exam.conceptual_exam_values.index_by(&:discipline_id)
    profile_discipline, other_discipline = @disciplines

    attributes = [{
      id: existing_values[other_discipline.id]&.id,
      discipline_id: other_discipline.id,
      value: concept_value
    }]

    attributes << { id: existing_values[profile_discipline.id].id, _destroy: true } if
      existing_values[profile_discipline.id]

    attributes
  end

  def concept_value
    conceptual_classroom_grade.exam_rule.conceptual_rounding_table&.rounding_table_values&.first&.value
  end

  def conceptual_classroom_grade
    @conceptual_classroom_grade ||= conceptual_classroom_grade_for(@classroom)
  end

  def conceptual_classroom_grade_for(classroom)
    classroom.classrooms_grades
             .joins(:exam_rule)
             .order(:id)
             .find_by(exam_rules: { score_type: ScoreTypes::CONCEPT })
  end
end
