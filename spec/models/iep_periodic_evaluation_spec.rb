require 'rails_helper'

RSpec.describe IepPeriodicEvaluation, type: :model do
  it { expect(subject).to belong_to(:iep_review_date) }
  it { expect(subject).to validate_presence_of(:iep_review_date_id) }

  describe 'discipline XOR knowledge area (exactly one)' do
    it 'is valid with only a discipline' do
      evaluation = build(:iep_periodic_evaluation)

      expect(evaluation).to be_valid
    end

    it 'is valid with only a knowledge area' do
      evaluation = build(:iep_periodic_evaluation, :by_knowledge_area)

      expect(evaluation).to be_valid
    end

    it 'is invalid without a discipline and without a knowledge area' do
      evaluation = build(:iep_periodic_evaluation, discipline: nil, knowledge_area: nil)

      expect(evaluation).not_to be_valid
      expect(evaluation.errors[:base]).to include(
        I18n.t('activerecord.errors.messages.component_or_experience_required')
      )
    end

    it 'is invalid with both a discipline and a knowledge area' do
      evaluation = build(:iep_periodic_evaluation, :by_knowledge_area, discipline: create(:discipline))

      expect(evaluation).not_to be_valid
    end
  end

  describe '#empty_content?' do
    let(:planning) { create(:iep_curricular_planning) }
    let(:planned_skill) { create(:iep_planned_skill, iep_curricular_planning: planning, description: 'Planejada') }
    let(:evaluation) do
      build(:iep_periodic_evaluation, iep: planning.iep, iep_review_date: planning.iep_review_date,
                                      discipline: planning.discipline, period_report: '', next_stage_adjustments: '')
    end

    it 'is true with blank texts and only untouched mirrors of the planning' do
      evaluation.iep_skill_evaluations.build(iep_planned_skill: planned_skill, description: 'Planejada')

      expect(evaluation.empty_content?).to eq(true)
    end

    it 'is false when a mirrored skill was classified' do
      evaluation.iep_skill_evaluations.build(iep_planned_skill: planned_skill, description: 'Planejada',
                                             status: IepSkillStatuses::IN_PROGRESS)

      expect(evaluation.empty_content?).to eq(false)
    end

    it 'is false when an extra skill was added' do
      evaluation.iep_skill_evaluations.build(description: 'Extra')

      expect(evaluation.empty_content?).to eq(false)
    end

    # A dispensada é conteúdo (mantém a linha e impede o espelho), mas não aparece.
    it 'is false when the only skill was dismissed, which also stays out of the visible skills' do
      evaluation.iep_skill_evaluations.build(iep_planned_skill: planned_skill, description: 'Planejada', dismissed: '1')

      expect(evaluation.empty_content?).to eq(false)
      expect(evaluation.visible_skill_evaluations).to be_empty
    end
  end

  # O espelho intocado nunca vai para o banco: se a habilidade sair da seção 4 antes de avaliada,
  # ela some da seção 5 em vez de ficar como "não consta mais no planejamento".
  describe 'saving' do
    it 'discards the untouched mirrors and keeps the classified and extra skills' do
      planning = create(:iep_curricular_planning)
      untouched = create(:iep_planned_skill, iep_curricular_planning: planning, description: 'Intocada')
      classified = create(:iep_planned_skill, iep_curricular_planning: planning, description: 'Classificada')
      evaluation = create(:iep_periodic_evaluation, iep: planning.iep, iep_review_date: planning.iep_review_date,
                                                    discipline: planning.discipline)
      evaluation.iep_skill_evaluations.build(iep_planned_skill: untouched, description: 'Intocada', position: 1)
      evaluation.iep_skill_evaluations.build(iep_planned_skill: classified, description: 'Classificada', position: 2,
                                             status: IepSkillStatuses::ACQUIRED)
      evaluation.iep_skill_evaluations.build(description: 'Extra', position: 3)

      evaluation.save!

      expect(evaluation.reload.iep_skill_evaluations.map(&:description)).to eq(%w[Classificada Extra])
    end
  end

  describe '#planning' do
    it 'finds the section 4 line of the same review and component in the plan held in memory' do
      plan = create(:individualized_educational_plan)
      review = create(:iep_review_date, iep: plan, review_date: Date.current)
      discipline = create(:discipline)
      planning = plan.iep_curricular_plannings.build(iep_review_date: review, discipline: discipline)
      plan.iep_curricular_plannings.build(iep_review_date: review, discipline: create(:discipline))
      evaluation = plan.iep_periodic_evaluations.build(iep_review_date: review, discipline: discipline)

      expect(evaluation.planning).to equal(planning)
      expect(evaluation).to be_mirrored
    end

    it 'is nil without a paired line, ignoring the one marked for destruction' do
      plan = create(:individualized_educational_plan)
      review = create(:iep_review_date, iep: plan, review_date: Date.current)
      discipline = create(:discipline)
      planning = create(:iep_curricular_planning, iep: plan, iep_review_date: review, discipline: discipline)
      plan.reload
      evaluation = plan.iep_periodic_evaluations.build(iep_review_date: review, discipline: discipline)
      plan.iep_curricular_plannings.detect { |line| line.id == planning.id }.mark_for_destruction

      expect(evaluation.planning).to be_nil
      expect(evaluation).not_to be_mirrored
    end
  end
end
