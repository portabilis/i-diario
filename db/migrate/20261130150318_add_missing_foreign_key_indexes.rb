# Estas colunas são chaves estrangeiras sem índice que as tenha como prefixo: a cada DELETE no
# registro pai, e a cada busca a partir dele, o PostgreSQL procura as filhas por
# WHERE <coluna> = $1 e, sem índice, varre a tabela filha inteira enquanto segura o lock. O
# índice completo, sem where, é o que serve à checagem da própria FK, que não filtra descarte.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha, e a reexecução morreria
# com "relation already exists"; como as migrations rodam por Entity, o DROP antes é o que permite
# rodar de novo a entidade que falhou.
class AddMissingForeignKeyIndexes < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  INDEXES = {
    'index_conceptual_exams_on_student_id' => 'conceptual_exams (student_id)',
    'index_school_calendar_events_on_classroom_id' => 'school_calendar_events (classroom_id)',
    'index_school_calendar_events_on_grade_id' => 'school_calendar_events (grade_id)',
    'index_school_calendar_events_on_batch_id' => 'school_calendar_events (batch_id)',
    'index_transfer_notes_on_teacher_id' => 'transfer_notes (teacher_id)',
    'index_iep_versions_on_published_by_id' => 'iep_versions (published_by_id)',
    'index_individualized_educational_plans_on_aee_teacher_id' => 'individualized_educational_plans (aee_teacher_id)',
    'index_students_users_on_user_id' => 'students_users (user_id)'
  }.freeze

  def up
    INDEXES.each do |name, target|
      execute "DROP INDEX CONCURRENTLY IF EXISTS #{name}"
      execute "CREATE INDEX CONCURRENTLY #{name} ON #{target}"
    end
  end

  def down
    INDEXES.each_key do |name|
      execute "DROP INDEX CONCURRENTLY IF EXISTS #{name}"
    end
  end
end
