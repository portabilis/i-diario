# O único índice de conceptual_exams que começa por (classroom_id, student_id) é o
# idx_unique_conceptual_exams, único e sobre (classroom_id, student_id, step_number), parcial em
# "discarded_at IS NULL AND NOT old_record". O planner só usa índice parcial quando o WHERE
# da consulta implica o predicado do índice, e as consultas da aplicação filtram apenas discarded_at
# (o default_scope kept), sem old_record: sobra o índice de discarded_at, que não é seletivo, e a
# tabela é varrida inteira a cada busca de nota conceitual por turma e aluno.
#
# Este índice não é único e cobre o mesmo par de colunas com o predicado que as consultas realmente
# aplicam, então passa a ser utilizável por elas. classroom_id vem primeiro porque as listagens da
# tela filtram só pela turma.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação é interrompida, e a reexecução
# morreria com "relation already exists"; como as migrations rodam por Entity, o DROP antes é o que
# permite rodar de novo a entidade que falhou.
class AddIndexToConceptualExamsOnClassroomAndStudent < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  INDEX_NAME = 'idx_conceptual_exams_classroom_student_not_discarded'.freeze

  def up
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"

    add_index :conceptual_exams,
              [:classroom_id, :student_id],
              where: 'discarded_at IS NULL',
              name: INDEX_NAME,
              algorithm: :concurrently
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
  end
end
