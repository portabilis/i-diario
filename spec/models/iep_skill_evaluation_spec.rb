require 'rails_helper'

RSpec.describe IepSkillEvaluation, type: :model do
  it { expect(subject).to belong_to(:iep_periodic_evaluation) }
  it { expect(subject).to validate_presence_of(:description) }

  let(:planning) { create(:iep_curricular_planning) }
  let(:planned_skill) { create(:iep_planned_skill, iep_curricular_planning: planning, description: 'Planejada') }
  let(:evaluation_line) do
    create(:iep_periodic_evaluation, iep: planning.iep, iep_review_date: planning.iep_review_date,
                                     discipline: planning.discipline)
  end

  describe 'status' do
    it 'accepts the listed statuses and the pending (nil) state' do
      IepSkillStatuses.list.each do |status|
        expect(build(:iep_skill_evaluation, status: status)).to be_valid
      end
      expect(build(:iep_skill_evaluation, status: nil)).to be_valid
    end

    it 'rejects a status outside the enumeration' do
      expect(build(:iep_skill_evaluation, status: 'partial')).not_to be_valid
    end

    # O formulário envia "" quando nenhum rádio está marcado (hidden antes dos rádios).
    it 'stores a blank status sent by the form as pending' do
      skill = create(:iep_skill_evaluation, status: '')

      expect(skill.reload.status).to be_nil
      expect(skill).to be_pending
    end
  end

  describe 'origin (from_planning)' do
    it 'is marked as coming from the planning when created linked to a planned skill' do
      skill = create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: planned_skill)

      expect(skill.from_planning).to eq(true)
      expect(skill).to be_dismissable
    end

    it 'is an extra skill, deleted for real, when created without a planned skill' do
      skill = create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line)

      expect(skill.from_planning).to eq(false)
      expect(skill).not_to be_unlinked
      expect(skill).not_to be_dismissable
    end

    it 'is deleted for real once the planned skill is gone' do
      skill = create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: planned_skill)
      planned_skill.destroy

      expect(skill.reload).to be_unlinked
      expect(skill).not_to be_dismissable
    end
  end

  # A lixeira da seção 5 numa habilidade ainda planejada grava a dispensa em vez de apagar a linha.
  describe 'dismissing (form flag)' do
    it 'records the dismissal once and clears it with "0"' do
      skill = create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: planned_skill)

      skill.update!(dismissed: '1')
      dismissed_at = skill.reload.dismissed_at
      expect(skill).to be_dismissed

      skill.update!(dismissed: '1')
      expect(skill.reload.dismissed_at).to eq(dismissed_at)

      skill.update!(dismissed: '0')
      expect(skill.reload).not_to be_dismissed
    end

    it 'is not an untouched mirror when dismissed before being classified' do
      skill = evaluation_line.iep_skill_evaluations.build(iep_planned_skill: planned_skill, description: 'Planejada',
                                                          dismissed: '1')

      expect(skill).not_to be_untouched_mirror
    end
  end

  # O vínculo vem de um hidden manipulável: só vale a habilidade da linha da seção 4 par.
  describe 'planned skill must belong to the paired planning' do
    it 'is valid when the planned skill is from the same plan, review and component' do
      skill = build(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: planned_skill)

      expect(skill).to be_valid
    end

    it 'is invalid when the planned skill is from another plan' do
      foreign = create(:iep_planned_skill)
      skill = build(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: foreign)

      expect(skill).not_to be_valid
      expect(skill.errors[:iep_planned_skill_id]).to be_present
    end

    it 'is invalid when the planned skill is from another review of the same plan' do
      other_review = create(:iep_review_date, iep: planning.iep, review_date: Date.current + 30)
      other_planning = create(:iep_curricular_planning, iep: planning.iep, iep_review_date: other_review,
                                                        discipline: planning.discipline)
      foreign = create(:iep_planned_skill, iep_curricular_planning: other_planning)
      skill = build(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: foreign)

      expect(skill).not_to be_valid
    end

    it 'is invalid when the planned skill is from another component of the same review' do
      other_planning = create(:iep_curricular_planning, iep: planning.iep, iep_review_date: planning.iep_review_date,
                                                        discipline: create(:discipline))
      foreign = create(:iep_planned_skill, iep_curricular_planning: other_planning)
      skill = build(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: foreign)

      expect(skill).not_to be_valid
    end
  end

  describe '#untouched_mirror?' do
    it 'is true for a new skill from the planning, pending and with the planned description' do
      skill = evaluation_line.iep_skill_evaluations.build(iep_planned_skill: planned_skill, description: 'Planejada')

      expect(skill).to be_untouched_mirror
    end

    it 'is false once classified, edited, extra or saved' do
      # A gravada vem primeiro: as demais, só construídas, repetem o texto e não passam pela validação.
      saved = create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, iep_planned_skill: planned_skill,
                                            description: 'Planejada', status: nil)
      classified = evaluation_line.iep_skill_evaluations.build(iep_planned_skill: planned_skill,
                                                               description: 'Planejada',
                                                               status: IepSkillStatuses::ACQUIRED)
      edited = evaluation_line.iep_skill_evaluations.build(iep_planned_skill: planned_skill, description: 'Editada')
      extra = evaluation_line.iep_skill_evaluations.build(description: 'Planejada')

      expect([classified, edited, extra, saved].map(&:untouched_mirror?)).to eq([false, false, false, false])
    end
  end

  # Mesma régua do JS da tabela; a dispensada fica de fora (não está na tabela e pode ser redigitada).
  describe 'description unique in the evaluation' do
    it 'rejects the same text ignoring case, accents and spaces, except against a dismissed skill' do
      create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, description: 'Ler palavras')
      create(:iep_skill_evaluation, iep_periodic_evaluation: evaluation_line, description: 'Escrever o nome',
                                    dismissed: '1')
      evaluation_line.reload

      duplicate = evaluation_line.iep_skill_evaluations.build(description: ' LER  PALAVRÁS ')
      redone = evaluation_line.iep_skill_evaluations.build(description: 'Escrever o nome')

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:description]).to eq(['já está na lista'])
      expect(redone).to be_valid
    end
  end

  it 'is pending while it has no status' do
    expect(build(:iep_skill_evaluation, status: nil)).to be_pending
    expect(build(:iep_skill_evaluation, status: IepSkillStatuses::ACQUIRED)).not_to be_pending
  end
end
