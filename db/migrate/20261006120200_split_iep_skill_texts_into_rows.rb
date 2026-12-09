class SplitIepSkillTextsIntoRows < ActiveRecord::Migration[5.0]
  # Cada linha de texto dos campos de habilidades das seções 4/5 vira uma habilidade
  # estruturada. SQL direto: a cópia não passa por callback nem auditoria, e os models já
  # ignoram as colunas de origem. NOT EXISTS mantém a migration reexecutável sem duplicar.
  # row_number() numera as posições sem buraco, porque linhas em branco são descartadas.
  # BTRIM com tabulação: TRIM só tira espaço, e uma linha só de tabulação viraria habilidade
  # que o model considera em branco.
  def up
    execute <<~SQL
      INSERT INTO iep_planned_skills (iep_curricular_planning_id, description, position, created_at, updated_at)
      SELECT lines.planning_id, lines.description,
             ROW_NUMBER() OVER (PARTITION BY lines.planning_id ORDER BY lines.ordinality),
             NOW(), NOW()
        FROM (
          SELECT planning.id AS planning_id, BTRIM(parts.line, E' \\t') AS description, parts.ordinality
            FROM iep_curricular_plannings planning
           CROSS JOIN LATERAL regexp_split_to_table(planning.skills_to_develop, E'\\r?\\n')
                      WITH ORDINALITY AS parts(line, ordinality)
           WHERE COALESCE(TRIM(planning.skills_to_develop), '') <> ''
             AND NOT EXISTS (
               SELECT 1 FROM iep_planned_skills skills
                WHERE skills.iep_curricular_planning_id = planning.id
             )
        ) lines
       WHERE lines.description <> ''
    SQL

    # As três colunas da seção 5 viram habilidades com a situação da coluna de origem, na ordem
    # adquiridas, em processo, não adquiridas. Nenhuma delas tem vínculo com o planejamento.
    execute <<~SQL
      INSERT INTO iep_skill_evaluations (iep_periodic_evaluation_id, description, status, from_planning,
                                         position, created_at, updated_at)
      SELECT lines.evaluation_id, lines.description, lines.status, FALSE,
             ROW_NUMBER() OVER (PARTITION BY lines.evaluation_id ORDER BY lines.status_order, lines.ordinality),
             NOW(), NOW()
        FROM (
          SELECT evaluation.id AS evaluation_id, columns.status, columns.status_order,
                 BTRIM(parts.line, E' \\t') AS description, parts.ordinality
            FROM iep_periodic_evaluations evaluation
           CROSS JOIN LATERAL (
             VALUES ('acquired', 1, evaluation.acquired_skills),
                    ('in_progress', 2, evaluation.in_progress_skills),
                    ('not_acquired', 3, evaluation.not_acquired_skills)
           ) AS columns(status, status_order, text)
           CROSS JOIN LATERAL regexp_split_to_table(COALESCE(columns.text, ''), E'\\r?\\n')
                      WITH ORDINALITY AS parts(line, ordinality)
           WHERE NOT EXISTS (
             SELECT 1 FROM iep_skill_evaluations existing
              WHERE existing.iep_periodic_evaluation_id = evaluation.id
           )
        ) lines
       WHERE lines.description <> ''
    SQL
  end

  # As colunas de texto ficam intactas até a remoção em release futura, então o rollback só
  # apaga as linhas estruturadas; o que foi cadastrado pela tela depois do up se perde.
  def down
    execute 'DELETE FROM iep_skill_evaluations'
    execute 'DELETE FROM iep_planned_skills'
  end
end
