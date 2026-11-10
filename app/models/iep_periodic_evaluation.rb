class IepPeriodicEvaluation < ApplicationRecord
  include IepComponentSelectable

  # As colunas de texto das habilidades foram substituídas por iep_skill_evaluations; ficam no
  # banco até a remoção em release futura e não devem ser lidas nem escritas.
  self.ignored_columns = %w[acquired_skills in_progress_skills not_acquired_skills]

  audited associated_with: :iep

  # touch: mantém o updated_at do plano (coluna "Última edição" do index) atualizado
  # quando o usuário edita só a seção 5, sem mexer em colunas do próprio plano.
  belongs_to :iep, class_name: 'IndividualizedEducationalPlan',
             foreign_key: :individualized_educational_plan_id, touch: true
  belongs_to :iep_review_date                          # revisão (1ª, 2ª...) a que a avaliação pertence

  validates :iep_review_date_id, presence: true

  # inverse_of explícito: o scope de ordenação desliga a detecção automática do inverso, e a
  # validação do vínculo com o planejamento lê esta linha pela habilidade.
  has_many :iep_skill_evaluations, -> { order(:position) }, dependent: :destroy, inverse_of: :iep_periodic_evaluation

  accepts_nested_attributes_for :iep_skill_evaluations,
                                allow_destroy: true,
                                reject_if: ->(attrs) { attrs['id'].blank? && attrs['description'].blank? }

  # O espelho intocado do planejamento não é gravado: se a habilidade sair da seção 4 antes de
  # ser avaliada, ela some daqui também, em vez de ficar como "não consta mais no planejamento".
  before_validation :discard_untouched_mirrors

  # Sem nenhum conteúdo preenchido — usado para remover a linha quando o usuário
  # esvazia o formulário do componente.
  def empty_content?
    period_report.blank? && next_stage_adjustments.blank? && live_skill_evaluations.empty?
  end

  # Habilidades que contam como conteúdo da linha: fora as removidas e os espelhos intocados. A
  # dispensada conta: é ela que impede o espelho de recriar a habilidade.
  def live_skill_evaluations
    iep_skill_evaluations.reject { |skill| skill.marked_for_destruction? || skill.untouched_mirror? }
  end

  # Habilidades que a tabela mostra: fora as removidas e as dispensadas (o espelho intocado entra,
  # pendente).
  def visible_skill_evaluations
    iep_skill_evaluations.reject { |skill| skill.marked_for_destruction? || skill.dismissed? }
  end

  # Linha da seção 4 que faz par com esta avaliação: mesma revisão e mesmo componente, lida do
  # plano em memória (inverse_of) para valer também no formulário ainda não salvo e na versão.
  def planning
    return if iep.nil?

    iep.iep_curricular_plannings.detect { |line| !line.marked_for_destruction? && paired_with?(line) }
  end

  # Espelhada do planejamento: a linha não pode ser removida na seção 5 enquanto existir na 4.
  def mirrored?
    planning.present?
  end

  def paired_with?(planning_line)
    planning_line.individualized_educational_plan_id == individualized_educational_plan_id &&
      planning_line.iep_review_date_id == iep_review_date_id &&
      planning_line.discipline_id == discipline_id &&
      planning_line.knowledge_area_id == knowledge_area_id
  end

  private

  def discard_untouched_mirrors
    iep_skill_evaluations.each { |skill| skill.mark_for_destruction if skill.untouched_mirror? }
  end
end
