# Impressão do plano de ensino por disciplina, já paginada e posicionada para a view só desenhar. O
# documento impresso tem a identificação, a faixa da tabela do plano de ensino e as caixas de texto
# da unidade temática (quando há), dos conteúdos, dos objetivos e dos campos do editor (metodologia,
# avaliação e referências), todas com a altura do texto mais a folga das caixas do editor e
# continuando na página seguinte quando não cabem.
class DisciplineTeachingPlanPdfData < PlanPdfData
  EDITOR_FIELDS = [
    [:methodology, 'methodology', 'Metodologia'],
    [:evaluation, 'avaliation', 'Avaliação'],
    [:references, 'references', 'Referências']
  ].freeze

  def initialize(entity_configuration:, discipline_teaching_plan:)
    super(entity_configuration: entity_configuration)
    @discipline_teaching_plan = discipline_teaching_plan
    @teaching_plan = discipline_teaching_plan.teaching_plan
  end

  private

  def title
    @title ||= Translator.t('navigation.discipline_teaching_plans')
  end

  def header_unity_name
    @teaching_plan.unity.name
  end

  def record_type
    'discipline'
  end

  def translation_group
    'teaching_plans'
  end

  def editor_fields
    EDITOR_FIELDS
  end

  def editor_record
    @teaching_plan
  end

  def identification_blocks
    [
      [{ label: 'Unidade', value: @teaching_plan.unity.name, colspan: 7 }],
      [{ label: 'Disciplina', value: @discipline_teaching_plan.discipline.to_s, colspan: 3 },
       { label: 'Série', value: @teaching_plan.grade.description, colspan: 4 }],
      [{ label: 'Professor', value: teacher_name, colspan: 3 },
       { label: 'Ano', value: @teaching_plan.year.to_s, colspan: 2 },
       { label: 'Período escolar', value: school_term_text, colspan: 2 }]
    ]
  end

  def build_pages
    new_page(first: true)
    identification
    @cursor += GAP

    title_table(Translator.t('navigation.teaching_plans_menu'))
    thematic_unit = @discipline_teaching_plan.thematic_unit.presence
    editor_box(attribute_label(:thematic_unit), thematic_unit) if thematic_unit
    editor_box(attribute_label(:contents), listed_text(@teaching_plan.contents_ordered))
    editor_box(attribute_label(:objectives), listed_text(@teaching_plan.objectives_ordered))
    editor_boxes
  end

  # --- textos --------------------------------------------------------------------------------

  # O plano de ensino pode não ter professor.
  def teacher_name
    @teaching_plan.teacher ? @teaching_plan.teacher.name : '-'
  end

  # O plano anual mostra o tipo de período; os demais, a etapa.
  def school_term_text
    return @teaching_plan.school_term_type.to_s if @teaching_plan.yearly?

    @teaching_plan.school_term_type_step_humanize
  end

  def listed_text(relation)
    items = relation.to_a
    items.empty? ? '-' : items.map(&:to_s).join("\n ")
  end

  def attribute_label(attribute)
    Translator.t("activerecord.attributes.discipline_teaching_plan.#{attribute}")
  end
end
