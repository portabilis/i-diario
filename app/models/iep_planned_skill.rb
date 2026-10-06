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

  before_validation :default_position

  private

  # Posição omitida vai para o fim da lista em memória (a tela sempre envia, o console não).
  def default_position
    return if position.present? || iep_curricular_planning.nil?

    self.position = iep_curricular_planning.iep_planned_skills.map(&:position).compact.max.to_i + 1
  end
end
