# Espelha, EM MEMÓRIA, o planejamento (seção 4) na avaliação periódica (seção 5) de um PEI para
# o formulário editável: cada linha da seção 4 sem par na seção 5 (mesma revisão e componente)
# ganha uma linha nova, e cada habilidade planejada sem avaliação ganha uma avaliação nova,
# pendente, apontando para ela. Nada é gravado aqui: a linha e a habilidade espelhadas só são
# persistidas quando o professor classifica, edita ou preenche algo (IepPeriodicEvaluation
# descarta o espelho intocado no save). Por isso:
# - habilidade incluída na seção 4 depois da avaliação aparece pendente na seção 5;
# - habilidade removida da seção 4 antes de avaliada some da seção 5; a já avaliada fica,
#   sinalizada (IepSkillEvaluation#unlinked?);
# - habilidade dispensada na seção 5 (lixeira) não volta: a linha dispensada continua gravada e
#   conta como já espelhada;
# - o que o professor já classificou nunca é sobrescrito.
#
# Chamar só depois de toda autorização e validação, para renderizar: o espelho intocado é
# podado num save (IndividualizedEducationalPlan#prune_empty_section_lines), mas um save depois
# do espelho não tem motivo para existir.
class IndividualizedEducationalPlanEvaluationMirror
  def self.apply(plan)
    new(plan).apply
  end

  def initialize(plan)
    @plan = plan
  end

  def apply
    live_plannings.each do |planning|
      evaluation = evaluation_for(planning) || build_evaluation(planning)
      mirror_skills(planning, evaluation)
    end

    plan
  end

  private

  attr_reader :plan

  def live_plannings
    plan.iep_curricular_plannings.reject(&:marked_for_destruction?)
  end

  def evaluation_for(planning)
    plan.iep_periodic_evaluations.detect do |evaluation|
      !evaluation.marked_for_destruction? && evaluation.paired_with?(planning)
    end
  end

  def build_evaluation(planning)
    plan.iep_periodic_evaluations.build(
      iep_review_date_id: planning.iep_review_date_id,
      discipline_id: planning.discipline_id,
      knowledge_area_id: planning.knowledge_area_id
    )
  end

  # Habilidade planejada ainda não salva (re-renderização de erro) não tem id para vincular e
  # fica de fora: aparece na próxima renderização, depois de gravada.
  def mirror_skills(planning, evaluation)
    evaluated = evaluation.iep_skill_evaluations.reject(&:marked_for_destruction?)
    linked_ids = evaluated.map(&:iep_planned_skill_id).compact
    position = evaluated.map(&:position).compact.max.to_i

    unmirrored_skills(planning, linked_ids).each do |skill|
      evaluation.iep_skill_evaluations.build(
        iep_planned_skill: skill, description: skill.description,
        from_planning: true, position: (position += 1)
      )
    end
  end

  def unmirrored_skills(planning, linked_ids)
    planning.live_planned_skills.reject { |skill| skill.new_record? || linked_ids.include?(skill.id) }
  end
end
