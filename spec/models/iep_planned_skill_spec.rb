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

  # Mesma régua do JS da lista: a repetida é recusada ignorando maiúsculas, acentos e espaços.
  describe 'description unique in the planning' do
    let(:planning) { create(:iep_curricular_planning) }

    before { create(:iep_planned_skill, iep_curricular_planning: planning, description: 'Identificar as partes da planta') }

    it 'rejects the same text in another case, without accents or with extra spaces' do
      planning.reload
      ['IDENTIFICAR AS PARTES DA PLANTA ', 'identificar  as partes da planta', 'Identificar as partes da plantá'].each do |text|
        skill = planning.iep_planned_skills.build(description: text)

        expect(skill).not_to be_valid, text
        expect(skill.errors[:description]).to eq(['já está na lista'])
      end
    end

    it 'names the field in the message carried by the planning line' do
      planning.reload.iep_planned_skills.build(description: 'identificar as partes da planta')

      expect(planning).not_to be_valid
      expect(planning.errors.full_messages).to include('Habilidade a desenvolver já está na lista')
    end

    it 'ignores a sibling marked for destruction and accepts a different text' do
      planning.reload
      planning.iep_planned_skills.to_a.first.mark_for_destruction # o mesmo objeto da coleção em memória
      replacement = planning.iep_planned_skills.build(description: 'Identificar as partes da planta')
      other = planning.iep_planned_skills.build(description: 'Classificar seres vivos')

      expect(replacement).to be_valid
      expect(other).to be_valid
    end
  end

  # A dispensa (lixeira da seção 5) só faz sentido enquanto a habilidade está planejada: sem ela,
  # a linha dispensada ficaria oculta para sempre no banco.
  it 'removes the dismissed evaluation and only unlinks the others when destroyed' do
    planning = create(:iep_curricular_planning)
    skill = create(:iep_planned_skill, iep_curricular_planning: planning)
    evaluation_line = create(:iep_periodic_evaluation, iep: planning.iep, iep_review_date: planning.iep_review_date,
                                                       discipline: planning.discipline)
    dismissed = create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: skill,
                                              description: skill.description, status: nil, dismissed: '1')
    classified = create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: skill,
                                               description: 'Outra cópia', status: IepSkillStatuses::ACQUIRED)

    skill.destroy

    expect(IepSkillEvaluation.exists?(dismissed.id)).to eq(false)
    expect(classified.reload.iep_planned_skill_id).to be_nil
    expect(classified).to be_unlinked
  end
end
