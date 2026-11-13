# Relatório Registros de conteúdos por disciplina - Registros de conteúdo: uma linha por registro,
# com a data, os conteúdos e, quando a configuração exibe, o registro das atividades.
class DisciplineContentRecordReportData < DisciplineContentsReportData
  DATE_COLUMN_WIDTH = 60

  def initialize(discipline_content_records:, **args)
    super(records: discipline_content_records, **args)

    @show_daily_activities = GeneralConfiguration.current.display_daily_activies_log
  end

  private

  def title
    'Registros de conteúdos por disciplina - Registros de conteúdo'
  end

  def preload_records(relation)
    relation.preload(
      discipline: :knowledge_area,
      content_record: [{ classroom: :unity }, { content_records_contents: :content }]
    )
  end

  def record_classroom(record)
    record.content_record.classroom
  end

  # A data tem largura fixa no cabeçalho e nas células.
  def general_columns_spec
    columns = [
      { label: 'Data', header_width: DATE_COLUMN_WIDTH, cell_width: DATE_COLUMN_WIDTH },
      { label: contents_label }
    ]
    columns << { label: 'Registro das atividades' } if @show_daily_activities
    columns
  end

  def general_texts(record)
    content_record = record.content_record
    texts = [content_record.record_date.strftime('%d/%m/%Y'), contents_text(content_record)]
    texts << content_record.daily_activities_record.to_s if @show_daily_activities
    texts
  end

  # Conteúdos na ordem em que foram vinculados ao registro.
  def contents_text(content_record)
    content_record.content_records_contents.sort_by(&:id).map(&:content).compact.map(&:to_s).join(', ')
  end
end
