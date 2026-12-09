# As tabelas associativas do planejamento são lidas pelos dois lados da associação, e os índices
# que elas já têm começam todos pela outra ponta. Sem índice que comece pela coluna da FK, a busca
# por objetivo, plano de ensino, disciplina ou área de conhecimento varre a associativa inteira, e o
# DELETE do registro pai faz o mesmo na checagem da FK. Os nomes das knowledge_area_*_knowledge_areas
# são explícitos porque o padrão do Rails passa do limite de 63 caracteres do identificador do
# PostgreSQL.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha, e a reexecução morreria
# com "relation already exists"; como as migrations rodam por Entity, o DROP antes de cada CREATE é
# o que permite rodar de novo a entidade que falhou.
class AddForeignKeyIndexesToPlanningJoinTables < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  INDEXES = {
    'index_objectives_lesson_plans_on_objective_id' => 'objectives_lesson_plans (objective_id)',
    'index_objectives_teaching_plans_on_teaching_plan_id' => 'objectives_teaching_plans (teaching_plan_id)',
    'index_discipline_teaching_plans_on_discipline_id' => 'discipline_teaching_plans (discipline_id)',
    'index_knowledge_area_teaching_plans_on_teaching_plan_id' => 'knowledge_area_teaching_plans (teaching_plan_id)',
    'idx_ka_tp_knowledge_areas_on_knowledge_area_id' =>
      'knowledge_area_teaching_plan_knowledge_areas (knowledge_area_id)',
    'idx_ka_lp_knowledge_areas_on_knowledge_area_id' =>
      'knowledge_area_lesson_plan_knowledge_areas (knowledge_area_id)'
  }.freeze

  def up
    INDEXES.each do |index_name, table_and_column|
      execute "DROP INDEX CONCURRENTLY IF EXISTS #{index_name}"
      execute "CREATE INDEX CONCURRENTLY #{index_name} ON #{table_and_column}"
    end
  end

  def down
    INDEXES.each_key do |index_name|
      execute "DROP INDEX CONCURRENTLY IF EXISTS #{index_name}"
    end
  end
end
