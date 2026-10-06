require 'rails_helper'

RSpec.describe IepPlannedSkill, type: :model do
  it { expect(subject).to belong_to(:iep_curricular_planning) }
  it { expect(subject).to validate_presence_of(:description) }

  it 'takes the position after the last skill of the planning when none is given' do
    planning = create(:iep_curricular_planning)
    create(:iep_planned_skill, iep_curricular_planning: planning, position: 3)
    planning.reload

    skill = planning.iep_planned_skills.build(description: 'Nova habilidade')

    expect(skill).to be_valid
    expect(skill.position).to eq(4)
  end

  # A avaliação já feita na seção 5 sobrevive à remoção da habilidade na seção 4, só perde o vínculo.
  it 'unlinks the evaluations made in section 5 when removed, instead of deleting them' do
    planning = create(:iep_curricular_planning)
    skill = create(:iep_planned_skill, iep_curricular_planning: planning)
    evaluation_line = create(:iep_periodic_evaluation, iep: planning.iep, iep_review_date: planning.iep_review_date,
                                                       discipline: planning.discipline)
    evaluation = create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: skill,
                                               description: skill.description)

    skill.destroy

    evaluation.reload
    expect(evaluation.iep_planned_skill_id).to be_nil
    expect(evaluation.from_planning).to eq(true)
    expect(evaluation).to be_unlinked
  end
end
