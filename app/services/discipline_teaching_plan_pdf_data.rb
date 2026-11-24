# Impressão do plano de ensino por disciplina, já paginada e posicionada para a view só desenhar: a
# disciplina na identificação e a unidade temática antes dos conteúdos.
class DisciplineTeachingPlanPdfData < TeachingPlanPdfData
  def initialize(entity_configuration:, discipline_teaching_plan:)
    super(entity_configuration: entity_configuration, plan: discipline_teaching_plan)
  end

  private

  def title
    @title ||= Translator.t('navigation.discipline_teaching_plans')
  end

  def record_type
    'discipline'
  end

  def subject_block
    { label: 'Disciplina', value: @plan.discipline.to_s }
  end

  def opening_field
    :thematic_unit
  end
end
