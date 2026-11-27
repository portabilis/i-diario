class IepCurricularPlanning < ApplicationRecord
  include IepMultiSelectable
  include IepComponentSelectable

  # A coluna de texto das habilidades foi substituída por iep_planned_skills; fica no banco até a
  # remoção em release futura e não deve ser lida nem escrita.
  self.ignored_columns = %w[skills_to_develop]

  audited associated_with: :iep

  # touch: mantém o updated_at do plano (coluna "Última edição" do index) atualizado
  # quando o usuário edita só a seção 4, sem mexer em colunas do próprio plano.
  belongs_to :iep, class_name: 'IndividualizedEducationalPlan',
             foreign_key: :individualized_educational_plan_id, touch: true
  belongs_to :iep_review_date                          # revisão (1ª, 2ª...) a que o planejamento pertence

  validates :iep_review_date_id, presence: true

  # class_name e foreign_key inferidos: a associação casa com o model
  # (IepCurricularPlanningOption) e a coluna com a convenção (iep_curricular_planning_id).
  has_many :iep_curricular_planning_options, dependent: :destroy
  # inverse_of explícito: o scope de ordenação desliga a detecção automática do inverso, e o
  # default_position da habilidade lê a lista em memória pelo pai.
  has_many :iep_planned_skills, -> { order(:position) }, dependent: :destroy, inverse_of: :iep_curricular_planning

  accepts_nested_attributes_for :iep_curricular_planning_options, allow_destroy: true
  # Habilidade nova sem descrição é descartada (a tela não a envia; protege o console e o replay).
  accepts_nested_attributes_for :iep_planned_skills,
                                allow_destroy: true,
                                reject_if: ->(attrs) { attrs['id'].blank? && attrs['description'].blank? }

  # Acomodações da seção 4 — mesma mecânica de multi-select por tipo das seções 2/3
  iep_multi_select :iep_curricular_planning_options,
                   :instructional_accommodation, :environmental_accommodation,
                   :assessment_accommodation

  # Sem nenhum conteúdo preenchido (textos, habilidades e acomodações) — usado para remover a
  # linha quando o usuário esvazia o formulário do componente.
  def empty_content?
    long_term_goal.blank? && stage_objectives.blank? && methodologies.blank? &&
      live_planned_skills.empty? &&
      iep_curricular_planning_options.reject(&:marked_for_destruction?).empty?
  end

  def live_planned_skills
    iep_planned_skills.reject(&:marked_for_destruction?)
  end
end
