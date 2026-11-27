class CreateIepPlannedSkills < ActiveRecord::Migration[5.0]
  def change
    create_table :iep_planned_skills do |t|
      t.integer :iep_curricular_planning_id, null: false
      t.text :description, null: false
      t.integer :position, null: false

      t.timestamps
    end

    add_index :iep_planned_skills, :iep_curricular_planning_id, name: :idx_iep_planned_skills_on_planning_id

    add_foreign_key :iep_planned_skills, :iep_curricular_plannings,
                    column: :iep_curricular_planning_id, on_delete: :cascade
  end
end
