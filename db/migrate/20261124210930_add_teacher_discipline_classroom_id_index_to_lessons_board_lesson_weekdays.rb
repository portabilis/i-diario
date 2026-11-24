# teacher_discipline_classroom_id é a coluna de junção com teacher_discipline_classrooms usada
# pelos filtros de professor, turma e disciplina do quadro de aulas: sem índice nela o planner
# varre a tabela inteira a cada junção. O nome é explícito porque o padrão do Rails tem 70
# caracteres, acima do limite de 63 do identificador do PostgreSQL.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha, e a reexecução morreria
# com "relation already exists"; como as migrations rodam por Entity, o DROP antes é o que permite
# rodar de novo a entidade que falhou.
class AddTeacherDisciplineClassroomIdIndexToLessonsBoardLessonWeekdays < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  INDEX_NAME = 'index_lessons_board_lesson_weekdays_on_tdc_id'.freeze

  def up
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
    execute "CREATE INDEX CONCURRENTLY #{INDEX_NAME} ON lessons_board_lesson_weekdays " \
            '(teacher_discipline_classroom_id)'
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{INDEX_NAME}"
  end
end
