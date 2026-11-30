# As seis colunas de contexto abaixo guardam a unidade, a turma, a disciplina, a área de
# conhecimento, o vínculo e o professor assumido da sessão, e todas são chave estrangeira.
# O PostgreSQL procura em users pela coluna de origem a cada DELETE na tabela apontada, e os
# filtros de usuários por essas colunas fazem a mesma leitura: sem índice, cada um desses
# acessos varre users inteira.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha, e a reexecução morreria
# com "relation already exists"; como as migrations rodam por Entity, o DROP antes é o que permite
# rodar de novo a entidade que falhou.
class AddContextIndexesToUsers < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  COLUMNS = %w[
    current_unity_id
    current_classroom_id
    current_discipline_id
    current_knowledge_area_id
    current_user_role_id
    assumed_teacher_id
  ].freeze

  def up
    COLUMNS.each do |column|
      execute "DROP INDEX CONCURRENTLY IF EXISTS index_users_on_#{column}"
      execute "CREATE INDEX CONCURRENTLY index_users_on_#{column} ON users (#{column})"
    end
  end

  def down
    COLUMNS.each do |column|
      execute "DROP INDEX CONCURRENTLY IF EXISTS index_users_on_#{column}"
    end
  end
end
