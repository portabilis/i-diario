# Habilidade avaliada numa linha da seção 5 (avaliação periódica). Tem descrição própria: editar
# aqui não altera a seção 4. Vem do planejamento (from_planning) ou é extra, incluída na seção 5.
#
# Estados que a tela sinaliza:
# - pending?: sem situação, ainda não classificada;
# - unlinked?: veio do planejamento e a habilidade de origem foi removida de lá (FK anulada);
# - dismissed?: o professor a tirou desta avaliação pela lixeira enquanto ela continua planejada
#   na seção 4. A linha fica gravada, fora da tabela, do PDF e da versão, para o espelho da
#   seção 4 não a trazer de volta; só a extra e a sem vínculo são apagadas de fato.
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
  validate :description_unique_in_evaluation

  before_validation :mark_origin, on: :create
  before_validation :default_position
  # O formulário envia "" quando nenhum rádio está marcado (hidden antes dos rádios): é pendente.
  before_validation :blank_status_as_pending

  def pending?
    status.blank?
  end

  def dismissed?
    dismissed_at.present?
  end

  # Virtual do formulário: "1" na lixeira de uma habilidade ainda planejada. A data só é gravada na
  # primeira dispensa, e "0" a desfaz.
  def dismissed=(value)
    self.dismissed_at = ActiveModel::Type::Boolean.new.cast(value) ? (dismissed_at || Time.current) : nil
  end

  def dismissed
    dismissed?
  end

  # Ainda planejada na seção 4: a lixeira dispensa em vez de apagar (apagar faria o espelho recriá-la).
  def dismissable?
    iep_planned_skill_id.present?
  end

  def unlinked?
    from_planning && iep_planned_skill_id.nil?
  end

  # Espelho do planejamento que o professor ainda não tocou: não é conteúdo da linha e não é
  # gravado, para a habilidade sumir da seção 5 se for removida da seção 4 antes de avaliada.
  def untouched_mirror?
    new_record? && iep_planned_skill_id.present? && status.blank? && !dismissed? &&
      description.to_s.strip == iep_planned_skill&.description.to_s.strip
  end

  private

  def mark_origin
    self.from_planning = true if iep_planned_skill_id.present?
  end

  def blank_status_as_pending
    self.status = status.presence
  end

  # Mesma régua do JS da lista: a repetida é recusada ignorando maiúsculas, acentos e espaços. A
  # dispensada fica de fora: ela não está na tabela, e o professor pode digitá-la de novo.
  def description_unique_in_evaluation
    return if description.blank? || dismissed? || iep_periodic_evaluation.nil?

    return unless listed_siblings.any? { |skill| IepSkillDescription.same?(skill.description, description) }

    errors.add(:description, :already_in_list)
  end

  def listed_siblings
    iep_periodic_evaluation.iep_skill_evaluations.reject do |skill|
      skill.equal?(self) || skill.marked_for_destruction? || skill.dismissed?
    end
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
