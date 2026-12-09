# As séries de uma avaliação (HABTM Avaliation#grades, o escopo by_grade_id e a view
# daily_note_statuses) são buscadas por avaliation_id e lidas por grade_id. Sem índice, cada
# busca é um Seq Scan na tabela inteira.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha, e a reexecução morreria
# com "relation already exists"; como as migrations rodam por Entity, o DROP antes é o que permite
# rodar de novo a entidade que falhou.
class AddIndexToAvaliationsGradesOnAvaliationIdAndGradeId < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  INDEX_NAME = 'index_avaliations_grades_on_avaliation_id_and_grade_id'.freeze

  def up
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
    execute "CREATE INDEX CONCURRENTLY #{INDEX_NAME} ON avaliations_grades (avaliation_id, grade_id)"
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
  end
end
