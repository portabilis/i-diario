# school_calendar_id é a FK para school_calendars. Quem lê por ela: o destroy do calendário
# (has_many :lesson_plans, dependent: :restrict_with_exception, e a checagem de FK do PostgreSQL).
# Nenhuma consulta de leitura filtra apenas por esta coluna, então o índice existe para cobrir a
# FK e não por uso em leitura: ele não deve ser removido de novo como índice sem uso.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha, e a reexecução morreria
# com "relation already exists"; como as migrations rodam por Entity, o DROP antes é o que permite
# rodar de novo a entidade que falhou.
class AddIndexToLessonPlansOnSchoolCalendarId < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  INDEX_NAME = 'index_lesson_plans_on_school_calendar_id'.freeze

  def up
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
    execute "CREATE INDEX CONCURRENTLY #{INDEX_NAME} ON lesson_plans (school_calendar_id)"
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
  end
end
