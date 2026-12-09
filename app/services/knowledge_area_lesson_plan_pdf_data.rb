# Impressão do plano de aula por áreas de conhecimento: a identificação traz as áreas do plano, e a
# tabela do plano, os campos de experiência quando há.
class KnowledgeAreaLessonPlanPdfData < LessonPlanPdfData
  def initialize(entity_configuration:, knowledge_area_lesson_plan:, teacher:)
    super(entity_configuration: entity_configuration, lesson_plan: knowledge_area_lesson_plan.lesson_plan,
          teacher: teacher)
    @knowledge_area_lesson_plan = knowledge_area_lesson_plan
  end

  private

  def title
    @title ||= Translator.t('navigation.knowledge_area_lesson_plans')
  end

  def record_type
    'knowledge_area'
  end

  def identification_blocks
    [
      [{ label: 'Unidade', value: @lesson_plan.unity.name, colspan: 4 }],
      [{ label: 'Áreas de conhecimento', value: knowledge_areas_text, colspan: 2 },
       { label: 'Turma', value: @lesson_plan.classroom.description, colspan: 2 }],
      [{ label: 'Professor', value: @teacher.name, colspan: 2 },
       { label: 'Data inicial', value: date_text(@lesson_plan.start_at) },
       { label: 'Data final', value: date_text(@lesson_plan.end_at) }]
    ]
  end

  def plan_cell
    return if @knowledge_area_lesson_plan.experience_fields.blank?

    [Translator.t('activerecord.attributes.knowledge_area_lesson_plan.experience_fields'),
     @knowledge_area_lesson_plan.experience_fields]
  end

  # A configuração geral remove o campo Objetivos dos planos de aula por áreas de conhecimento, na
  # tela e na impressão.
  def objectives?
    !GeneralConfiguration.current.remove_lesson_plan_objectives
  end

  # A tabela do parecer começa na página seguinte quando sobram menos de MIN_BOX_SPACE.
  def additional_information_table
    new_page if space_left < MIN_BOX_SPACE
    super
  end

  # Áreas de conhecimento do plano que ainda existem (a descartada fica de fora). A consulta não
  # ordena, como a do relatório impresso: o banco devolve as áreas na ordem física da tabela, em que
  # a área atualizada depois das outras vem por último.
  def knowledge_areas_text
    ids = @knowledge_area_lesson_plan.knowledge_area_lesson_plan_knowledge_areas.pluck(:knowledge_area_id)

    KnowledgeArea.where(id: ids).map(&:to_s).join(', ')
  end
end
