class CreateIepSkillEvaluations < ActiveRecord::Migration[5.0]
  def change
    create_table :iep_skill_evaluations do |t|
      t.integer :iep_periodic_evaluation_id, null: false
      # Nulo com from_planning: a habilidade saiu do planejamento depois de avaliada.
      t.integer :iep_planned_skill_id
      t.boolean :from_planning, null: false, default: false
      t.text :description, null: false
      # Nulo = pendente de classificação (ver IepSkillStatuses).
      t.string :status
      t.integer :position, null: false

      t.timestamps
    end

    add_index :iep_skill_evaluations, :iep_periodic_evaluation_id, name: :idx_iep_skill_evaluations_on_evaluation_id
    add_index :iep_skill_evaluations, :iep_planned_skill_id, name: :idx_iep_skill_evaluations_on_planned_skill_id

    add_foreign_key :iep_skill_evaluations, :iep_periodic_evaluations,
                    column: :iep_periodic_evaluation_id, on_delete: :cascade
    add_foreign_key :iep_skill_evaluations, :iep_planned_skills,
                    column: :iep_planned_skill_id, on_delete: :nullify
  end
end
