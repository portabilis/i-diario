# Base das impressões de plano de ensino (por disciplina e por áreas de conhecimento), já paginadas e
# posicionadas para a view só desenhar. O documento impresso tem a identificação, a faixa da tabela do
# plano de ensino e as caixas de texto do campo de abertura do plano (quando há), dos conteúdos, dos
# objetivos e dos campos do editor (metodologia, avaliação e referências), todas com a altura do
# texto mais a folga das caixas do editor e continuando na página seguinte quando não cabem.
#
# A subclasse informa o título, o tipo do plano nas chaves de tradução (`record_type`), o bloco da
# identificação ao lado da série (`subject_block`) e o campo de abertura do plano (`opening_field`).
class TeachingPlanPdfData < PlanPdfData
  EDITOR_FIELDS = [
    [:methodology, 'methodology', 'Metodologia'],
    [:evaluation, 'avaliation', 'Avaliação'],
    [:references, 'references', 'Referências']
  ].freeze

  def initialize(entity_configuration:, plan:)
    super(entity_configuration: entity_configuration)
    @plan = plan
    @teaching_plan = plan.teaching_plan
  end

  private

  # --- definidos pela subclasse ----------------------------------------------------------------

  # Rótulo e valor do bloco ao lado da série na identificação.
  def subject_block
    raise NotImplementedError
  end

  # Atributo do plano impresso antes dos conteúdos, quando preenchido.
  def opening_field
    raise NotImplementedError
  end

  # --- documento ---------------------------------------------------------------------------

  def header_unity_name
    @teaching_plan.unity.name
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
      [subject_block.merge(colspan: 3),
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
    opening_text = @plan.send(opening_field).presence
    editor_box(attribute_label(opening_field), opening_text) if opening_text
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
    Translator.t("activerecord.attributes.#{record_type}_teaching_plan.#{attribute}")
  end
end
