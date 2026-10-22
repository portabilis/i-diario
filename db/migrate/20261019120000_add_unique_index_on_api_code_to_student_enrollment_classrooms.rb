# api_code é o id da enturmação no i-Educar, e a sincronização busca a linha por ele com
# with_discarded: cada api_code preenchido tem de ter uma linha só, descartadas inclusive. Com o índice
# único, dois workers gravando a mesma enturmação ao mesmo tempo terminam em RecordNotUnique no
# segundo INSERT, e o retry do synchronizer reencontra a linha e faz UPDATE. O índice de cinco colunas
# começa por api_code e fica redundante.
#
# O índice único é parcial e deixa de fora o api_code vazio (ou só com espaços): a sincronização sempre
# grava o id do i-Educar e nunca busca nem grava código vazio, então as linhas com código vazio não são
# cópias de uma mesma enturmação e costumam ser de alunos diferentes. O índice comum em api_code é o
# da busca da sincronização: ela roda como prepared statement, e num plano genérico o Postgres não
# consegue usar o índice parcial, porque não prova que o parâmetro é diferente de vazio.
#
# A migration roda na base mestre e em cada Entity, e a primeira base com api_code preenchido repetido
# interrompe o db:migrate das seguintes. Por isso ela confere as duplicatas antes e para com a contagem
# da base, em vez de deixar o CREATE UNIQUE INDEX falhar na primeira chave repetida.
#
# CONCURRENTLY deixa um índice INVALID para trás quando a criação falha (uma cópia gravada entre a
# conferência e o fim do CREATE, por exemplo), e a reexecução morreria com "relation already
# exists"; o DROP antes é o que permite rodar de novo a base que falhou.
class AddUniqueIndexOnApiCodeToStudentEnrollmentClassrooms < ActiveRecord::Migration[5.0]
  disable_ddl_transaction!

  LOOKUP_INDEX_NAME = 'index_student_enrollment_classrooms_on_api_code'.freeze
  UNIQUE_INDEX_NAME = 'index_student_enrollment_classrooms_on_api_code_unique'.freeze
  MULTIPLE_COLUMNS_INDEX_NAME = 'index_student_enrollment_classrooms_on_multiple_columns'.freeze
  FILLED_API_CODE = "btrim(api_code) <> ''".freeze
  SAMPLE_SIZE = 10

  def up
    raise_if_duplicated_api_codes

    execute "DROP INDEX CONCURRENTLY IF EXISTS #{LOOKUP_INDEX_NAME}"
    execute "CREATE INDEX CONCURRENTLY #{LOOKUP_INDEX_NAME} ON student_enrollment_classrooms (api_code)"
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{UNIQUE_INDEX_NAME}"
    execute "CREATE UNIQUE INDEX CONCURRENTLY #{UNIQUE_INDEX_NAME} ON student_enrollment_classrooms (api_code) " \
            "WHERE #{FILLED_API_CODE}"
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{MULTIPLE_COLUMNS_INDEX_NAME}"
  end

  def down
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{MULTIPLE_COLUMNS_INDEX_NAME}"
    execute <<~SQL
      CREATE UNIQUE INDEX CONCURRENTLY #{MULTIPLE_COLUMNS_INDEX_NAME} ON student_enrollment_classrooms
        (api_code, student_enrollment_id, classrooms_grade_id, joined_at, left_at)
    SQL
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{UNIQUE_INDEX_NAME}"
    execute "DROP INDEX CONCURRENTLY IF EXISTS #{LOOKUP_INDEX_NAME}"
  end

  private

  def raise_if_duplicated_api_codes
    duplicated = select_rows(<<~SQL)
      SELECT api_code, count(*)
        FROM student_enrollment_classrooms
       WHERE #{FILLED_API_CODE}
       GROUP BY api_code
      HAVING count(*) > 1
       ORDER BY api_code
    SQL
    return if duplicated.empty?

    extra_rows = duplicated.sum { |_api_code, count| count.to_i - 1 }
    examples = duplicated.first(SAMPLE_SIZE).map { |api_code, _count| api_code.inspect }

    raise "A base #{select_value('SELECT current_database()')} tem #{duplicated.size} api_code com mais de " \
          "uma linha em student_enrollment_classrooms (descartadas inclusive), #{extra_rows} linhas a mais, " \
          "por exemplo #{examples.join(', ')}. Remova as cópias, mantendo uma linha por api_code, antes de " \
          'criar o índice único.'
  end
end
