# A validação de unicidade de login e a busca por login do Devise consultam users com
# login = $1, e o único índice que existe sobre a coluna é parcial
# (index_users_on_login, WHERE COALESCE(login, '') <> ''): o planner só usa índice parcial
# quando consegue provar o predicado a partir do WHERE da consulta, e a igualdade não implica
# o COALESCE, então as duas consultas varrem a tabela inteira. O índice sobre lower(login) não
# serve, porque a expressão não casa com a comparação direta da coluna.
#
# Este índice é só de busca: sem unique e sem where, para não mexer na unicidade, que continua
# sendo a do índice parcial e aceita vários logins vazios. O nome é explícito porque o nome
# padrão do Rails já pertence ao índice parcial.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha, e a reexecução morreria
# com "relation already exists"; como as migrations rodam por Entity, o DROP antes é o que permite
# rodar de novo a entidade que falhou.
class AddLoginLookupIndexToUsers < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  INDEX_NAME = 'index_users_on_login_lookup'.freeze

  def up
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
    execute "CREATE INDEX CONCURRENTLY #{INDEX_NAME} ON users (login)"
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
  end
end
