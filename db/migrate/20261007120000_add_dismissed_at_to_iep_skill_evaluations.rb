class AddDismissedAtToIepSkillEvaluations < ActiveRecord::Migration[5.0]
  # Habilidade planejada que o professor tirou da avaliação (lixeira da seção 5): a linha fica
  # gravada, com a data, para a seção 5 não a espelhar de novo a partir da seção 4.
  def change
    add_column :iep_skill_evaluations, :dismissed_at, :datetime
  end
end
