# Habilidade avaliada numa linha da seção 5 (avaliação periódica). Tem descrição própria: editar
# aqui não altera a seção 4. Vem do planejamento (from_planning) ou é extra, incluída na seção 5.
#
# Estados que a tela sinaliza:
# - pending?: sem situação, ainda não classificada;
# - unlinked?: veio do planejamento e a habilidade de origem foi removida de lá (FK anulada).
class IepSkillEvaluation < ApplicationRecord
  audited associated_with: :iep
  delegate :iep, to: :iep_periodic_evaluation

  # touch: cascateia até o plano para atualizar o updated_at (coluna "Última edição" do index).
  belongs_to :iep_periodic_evaluation, touch: true, inverse_of: :iep_skill_evaluations
  belongs_to :iep_planned_skill

  validates :description, presence: true
  validates :position, presence: true, numericality: { only_integer: true }
  validates :status, inclusion: { in: IepSkillStatuses.list }, allow_nil: true
  validate :planned_skill_belongs_to_paired_planning

  before_validation :mark_origin, on: :create
  before_validation :default_position

  def pending?
    status.blank?
  end

  def unlinked?
    from_planning && iep_planned_skill_id.nil?
  end

  # Só sai da seção 5 o que não está (mais) no planejamento: o que está lá reapareceria pendente.
  def removable?
    !from_planning || unlinked?
  end

  # Espelho do planejamento que o professor ainda não tocou: não é conteúdo da linha e não é
  # gravado, para a habilidade sumir da seção 5 se for removida da seção 4 antes de avaliada.
  def untouched_mirror?
    new_record? && iep_planned_skill_id.present? && status.blank? &&
      description.to_s.strip == iep_planned_skill&.description.to_s.strip
  end

  private

  def mark_origin
    self.from_planning = true if iep_planned_skill_id.present?
  end

  def default_position
    return if position.present? || iep_periodic_evaluation.nil?

    self.position = iep_periodic_evaluation.iep_skill_evaluations.map(&:position).compact.max.to_i + 1
  end

  # O vínculo vem de um hidden manipulável e a FK só garante que a habilidade existe: ela precisa
  # ser da linha da seção 4 que faz par com esta avaliação (mesmo plano, revisão e componente).
  def planned_skill_belongs_to_paired_planning
    return if iep_planned_skill_id.blank?

    planning = iep_planned_skill&.iep_curricular_planning
    evaluation = iep_periodic_evaluation
    return if planning && evaluation && evaluation.paired_with?(planning)

    errors.add(:iep_planned_skill_id, :invalid)
  end
end
