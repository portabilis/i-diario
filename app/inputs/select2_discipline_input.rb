class Select2DisciplineInput < Select2Input

  def input(wrapper_options)
    raise "User must be passed" unless options[:user].is_a? User

    if options[:user].current_discipline.present? && !grouper_area_choice?
      input_html_options[:readonly] = 'readonly' unless options[:admin_or_employee].presence
      input_html_options[:value] = input_value if input_html_options[:value].blank?
    end

    super(wrapper_options)
  end

  def parse_collection
    user = options[:user]

    if grouper_area_choice?
      options[:elements] = DisciplineDecorator.data_for_select2(grouper_area_disciplines(user))

      return super
    end

    if record_discipline_choice?
      options[:elements] = DisciplineDecorator.data_for_select2([options[:record].discipline])

      return super
    end

    disciplines =
      if options[:record]&.persisted? && options[:record]&.discipline
        Discipline.where(id: options[:record].discipline.id)
      elsif options[:admin_or_employee].presence
        Discipline.by_classroom(user.current_classroom_id)
      elsif user.current_discipline_id?
        Discipline.where(id: user.current_discipline_id)
      elsif user.current_teacher.present? && options[:grade_id]
        Discipline.by_grade(options[:grade_id]).by_teacher_id(user.current_teacher.id, current_school_year)
      elsif user.current_teacher.present? && options[:classroom_id]
        Discipline.by_classroom(options[:classroom_id]).by_teacher_id(user.current_teacher.id, current_school_year)
      elsif user.current_unity.present? && options[:grade_id]
        Discipline.by_unity_id(user.current_unity.id, current_school_year).by_grade(options[:grade_id])
      end

    options[:elements] = disciplines.present? ? disciplines.grouped_by_knowledge_area : []

    super
  end

  private

  # Com without_grouper, o perfil na agrupadora oferece as disciplinas reais da área em que o
  # professor do perfil tem vínculo na turma, e o campo deixa de ser travado
  def grouper_area_choice?
    return false unless options[:without_grouper]
    return false if options[:record]&.persisted?

    options[:user].current_discipline&.grouper?
  end

  # Com without_grouper o registro salvo mostra o nome da disciplina em que foi lançado; o ramo
  # padrão rotula por Discipline#to_s, que devolve o nome da área para toda disciplina de área que
  # agrupa descritores
  def record_discipline_choice?
    return false unless options[:without_grouper]
    return false unless options[:record]&.persisted?

    options[:record].discipline.present?
  end

  def grouper_area_disciplines(user)
    Discipline.not_grouper
              .where(knowledge_area_id: user.current_discipline.knowledge_area_id)
              .by_teacher_and_classroom(user.current_teacher&.id, user.current_classroom_id)
              .ordered
  end

  def input_value
    return options[:record].discipline_id if options[:record]&.persisted?

    options[:user].current_discipline.id unless options[:admin_or_employee].presence
  end
end
