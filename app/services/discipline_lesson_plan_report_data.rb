# Relatório Registros de conteúdos por disciplina - Planos de aula: uma linha por plano, com as
# datas inicial e final e os conteúdos.
class DisciplineLessonPlanReportData < DisciplineContentsReportData
  DATE_COLUMN_WIDTH = 60

  def initialize(discipline_lesson_plans:, **args)
    super(records: discipline_lesson_plans, **args)
  end

  private

  def title
    'Registros de conteúdos por disciplina - Planos de aula'
  end

  def preload_records(relation)
    relation.preload(
      discipline: :knowledge_area,
      lesson_plan: [{ classroom: :unity }, { contents_lesson_plans: :content }]
    )
  end

  def record_classroom(record)
    record.lesson_plan.classroom
  end

  # As datas têm largura fixa só no cabeçalho: as células das linhas não a definem, e a largura da
  # coluna sai do prawn-table, que a alarga quando os conteúdos não ocupam a folha.
  def general_columns_spec
    [
      { label: 'Data inicial', header_width: DATE_COLUMN_WIDTH },
      { label: 'Data final', header_width: DATE_COLUMN_WIDTH },
      { label: contents_label }
    ]
  end

  def general_texts(record)
    lesson_plan = record.lesson_plan

    [lesson_plan.start_at.strftime('%d/%m/%Y'), lesson_plan.end_at.strftime('%d/%m/%Y'), contents_text(lesson_plan)]
  end

  # Conteúdos na posição em que foram ordenados no plano, com o vínculo mais antigo primeiro no
  # empate; vínculo sem posição vai para o fim, como o NULL na ordenação do banco.
  def contents_text(lesson_plan)
    lesson_plan.contents_lesson_plans
               .sort_by { |link| [link.position.nil? ? 1 : 0, link.position.to_i, link.id] }
               .map(&:content).compact.map(&:to_s).join(', ')
  end
end
