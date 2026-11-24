# Impressão do plano de ensino por áreas de conhecimento, já paginada e posicionada para a view só
# desenhar: as áreas na identificação e os campos de experiência antes dos conteúdos.
class KnowledgeAreaTeachingPlanPdfData < TeachingPlanPdfData
  def initialize(entity_configuration:, knowledge_area_teaching_plan:)
    super(entity_configuration: entity_configuration, plan: knowledge_area_teaching_plan)
  end

  private

  def title
    @title ||= Translator.t('navigation.knowledge_area_teaching_plans')
  end

  def record_type
    'knowledge_area'
  end

  def subject_block
    { label: 'Áreas de conhecimento', value: knowledge_areas_text }
  end

  def opening_field
    :experience_fields
  end

  # Áreas de conhecimento do plano que ainda existem (a descartada fica de fora). A consulta não
  # ordena: o banco devolve as áreas na ordem física da tabela, em que a área atualizada depois das
  # outras vem por último.
  def knowledge_areas_text
    ids = @plan.knowledge_area_teaching_plan_knowledge_areas.pluck(:knowledge_area_id)

    KnowledgeArea.where(id: ids).map(&:to_s).join(', ')
  end

  def teacher_name
    @teaching_plan.teacher.name
  end

  # Sem conteúdo, a caixa sai vazia.
  def listed_text(relation)
    return relation.to_a.map(&:to_s).join("\n ") if relation.klass == Content

    super
  end

  # O rótulo dos objetivos é o do plano de ensino por disciplina.
  def attribute_label(attribute)
    return Translator.t('activerecord.attributes.discipline_teaching_plan.objectives') if attribute == :objectives

    super
  end
end
