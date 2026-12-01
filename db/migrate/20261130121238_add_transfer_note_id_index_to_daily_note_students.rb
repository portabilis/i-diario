# transfer_note_id é a FK para transfer_notes e é lida sempre pelo lado do pai: na leitura das
# notas de transferência por etapa (StudentNotesQuery#transfer_notes), na limpeza e na exclusão da
# nota de transferência (TransferNotes e DisciplineRecordsDestroyer) e na checagem da FK quando uma
# transfer_notes é apagada. Sem índice nela, cada um desses acessos varre daily_note_students
# inteira, que é tabela de lançamento quente.
#
# O índice é parcial porque a coluna é nula na maioria das linhas (só a nota lançada por
# transferência a preenche) e todo acesso pelo pai implica o predicado: a igualdade da junção, o
# IN (...) e a checagem da FK são operadores estritos, e o PostgreSQL deduz IS NOT NULL deles.
# Fica com as poucas linhas preenchidas em vez de milhões de nulos, e não pesa no INSERT da nota
# que nasce com a coluna nula.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha, e a reexecução morreria
# com "relation already exists"; como as migrations rodam por Entity, o DROP antes é o que permite
# rodar de novo a entidade que falhou.
class AddTransferNoteIdIndexToDailyNoteStudents < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  INDEX_NAME = 'index_daily_note_students_on_transfer_note_id'.freeze

  def up
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
    execute "CREATE INDEX CONCURRENTLY #{INDEX_NAME} ON daily_note_students (transfer_note_id) " \
            'WHERE transfer_note_id IS NOT NULL'
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
  end
end
