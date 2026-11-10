# Habilidade a desenvolver de uma linha da seção 4 (planejamento curricular), na ordem em que
# foi cadastrada. É a origem das habilidades que a seção 5 da mesma revisão e componente avalia.
class IepPlannedSkill < ApplicationRecord
  audited associated_with: :iep
  delegate :iep, to: :iep_curricular_planning

  # touch: cascateia até o plano para atualizar o updated_at (coluna "Última edição" do index).
  belongs_to :iep_curricular_planning, touch: true, inverse_of: :iep_planned_skills

  # nullify: a avaliação já feita na seção 5 sobrevive à remoção da habilidade no planejamento,
  # sinalizada como "não consta mais no planejamento" (from_planning sem vínculo).
  has_many :iep_skill_evaluations, dependent: :nullify

  validates :description, presence: true
  validates :position, presence: true, numericality: { only_integer: true }
  validate :description_unique_in_planning

  before_validation :default_position
  # prepend: roda antes do nullify. A dispensa (lixeira da seção 5) só existe para a habilidade
  # ainda planejada; sem a habilidade ela ficaria oculta para sempre como linha órfã.
  before_destroy :destroy_dismissed_evaluations, prepend: true

  private

  # Mesma régua do JS da lista: a repetida é recusada ignorando maiúsculas, acentos e espaços.
  # Compara com as irmãs em memória para valer também nas linhas novas de um mesmo envio.
  def description_unique_in_planning
    return if description.blank? || iep_curricular_planning.nil?

    return unless listed_siblings.any? { |skill| IepSkillDescription.same?(skill.description, description) }

    errors.add(:description, :already_in_list)
  end

  def listed_siblings
    iep_curricular_planning.iep_planned_skills.reject { |skill| skill.equal?(self) || skill.marked_for_destruction? }
  end

  def destroy_dismissed_evaluations
    iep_skill_evaluations.select(&:dismissed?).each(&:destroy)
  end

  # Posição omitida vai para o fim da lista em memória (a tela sempre envia, o console não).
  def default_position
    return if position.present? || iep_curricular_planning.nil?

    self.position = iep_curricular_planning.iep_planned_skills.map(&:position).compact.max.to_i + 1
  end
end
