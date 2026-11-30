# school_calendar_id é a FK para school_calendars. Quem lê por ela: o destroy do calendário
# (has_many :daily_frequencies, dependent: :restrict_with_exception, e a checagem de FK do
# PostgreSQL) e a consulta de atividade da etapa (DailyFrequency.by_school_calendar_id). Sem
# índice, cada uma dessas leituras é um Seq Scan em daily_frequencies, uma das maiores tabelas
# do banco.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha, e a reexecução morreria
# com "relation already exists"; como as migrations rodam por Entity, o DROP antes é o que permite
# rodar de novo a entidade que falhou.
class AddIndexToDailyFrequenciesOnSchoolCalendarId < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  INDEX_NAME = 'index_daily_frequencies_on_school_calendar_id'.freeze

  def up
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
    execute "CREATE INDEX CONCURRENTLY #{INDEX_NAME} ON daily_frequencies (school_calendar_id)"
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
  end
end
