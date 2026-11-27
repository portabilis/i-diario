require 'rails_helper'

# Espelha a seção 4 na seção 5 em memória: linhas e habilidades pendentes para o formulário,
# sem gravar nada.
RSpec.describe IndividualizedEducationalPlanEvaluationMirror, type: :service do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) { |example| entity.using_connection { example.run } }

  let(:plan) { create(:individualized_educational_plan) }
  let(:review) { create(:iep_review_date, iep: plan, review_date: Date.current) }
  let(:discipline) { create(:discipline) }
  let!(:planning) { create(:iep_curricular_planning, iep: plan, iep_review_date: review, discipline: discipline) }
  let!(:first_skill) do
    create(:iep_planned_skill, iep_curricular_planning: planning, description: 'Primeira', position: 1)
  end
  let!(:second_skill) do
    create(:iep_planned_skill, iep_curricular_planning: planning, description: 'Segunda', position: 2)
  end

  it 'builds, unsaved, a section 5 line for each section 4 line without a pair, with its skills pending' do
    described_class.apply(plan.reload)

    line = plan.iep_periodic_evaluations.first
    expect(line).to be_new_record
    expect(line.iep_review_date_id).to eq(review.id)
    expect(line.discipline_id).to eq(discipline.id)
    expect(line.iep_skill_evaluations.map { |skill| [skill.iep_planned_skill_id, skill.description, skill.position] })
      .to eq([[first_skill.id, 'Primeira', 1], [second_skill.id, 'Segunda', 2]])
    expect(line.iep_skill_evaluations).to all(be_pending)
    expect(line.iep_skill_evaluations).to all(be_untouched_mirror)
    expect(IepPeriodicEvaluation.count).to eq(0)
  end

  it 'completes an existing section 5 line only with the planned skills not evaluated yet, after the saved ones' do
    evaluation = create(:iep_periodic_evaluation, iep: plan, iep_review_date: review, discipline: discipline)
    create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation, iep_planned_skill: first_skill,
                                  description: 'Primeira', position: 1, status: IepSkillStatuses::ACQUIRED)
    create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation, description: 'Extra', position: 2)

    described_class.apply(plan.reload)

    expect(plan.iep_periodic_evaluations.size).to eq(1)
    skills = plan.iep_periodic_evaluations.first.iep_skill_evaluations
    expect(skills.map { |skill| [skill.description, skill.position, skill.new_record?] })
      .to eq([['Primeira', 1, false], ['Extra', 2, false], ['Segunda', 3, true]])
  end

  # A lixeira da seção 5 numa habilidade ainda planejada grava a dispensa; o espelho a respeita.
  it 'does not mirror again a planned skill whose evaluation was dismissed' do
    evaluation = create(:iep_periodic_evaluation, iep: plan, iep_review_date: review, discipline: discipline)
    create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation, iep_planned_skill: first_skill,
                                  description: 'Primeira', position: 1, status: nil, dismissed: '1')

    described_class.apply(plan.reload)

    skills = plan.iep_periodic_evaluations.first.iep_skill_evaluations
    expect(skills.map { |skill| [skill.description, skill.dismissed?, skill.new_record?] })
      .to eq([['Primeira', true, false], ['Segunda', false, true]])
    expect(plan.iep_periodic_evaluations.first.visible_skill_evaluations.map(&:description)).to eq(['Segunda'])
  end

  it 'pairs lines by review and component, by discipline or by field of experience' do
    knowledge_area = create(:knowledge_area)
    create(:iep_curricular_planning, :by_knowledge_area, iep: plan, iep_review_date: review,
                                                         knowledge_area: knowledge_area)
    other_review = create(:iep_review_date, iep: plan, review_date: Date.current + 30)
    create(:iep_curricular_planning, iep: plan, iep_review_date: other_review, discipline: discipline)

    described_class.apply(plan.reload)

    pairs = plan.iep_periodic_evaluations.map do |line|
      [line.iep_review_date_id, line.discipline_id, line.knowledge_area_id]
    end
    expect(pairs).to contain_exactly([review.id, discipline.id, nil], [review.id, nil, knowledge_area.id],
                                     [other_review.id, discipline.id, nil])
  end

  it 'ignores a section 4 line marked for destruction and a planned skill not saved yet' do
    plan.reload
    plan.iep_curricular_plannings.first.iep_planned_skills.build(description: 'Ainda não salva')
    other = plan.iep_curricular_plannings.build(iep_review_date: review, discipline: create(:discipline))
    other.mark_for_destruction

    described_class.apply(plan)

    expect(plan.iep_periodic_evaluations.size).to eq(1)
    expect(plan.iep_periodic_evaluations.first.iep_skill_evaluations.map(&:description)).to eq(%w[Primeira Segunda])
  end

  it 'leaves the plan without new records when saved right after mirroring an untouched form' do
    described_class.apply(plan.reload)

    plan.save!

    expect(IepPeriodicEvaluation.count).to eq(0)
    expect(IepSkillEvaluation.count).to eq(0)
  end
end
