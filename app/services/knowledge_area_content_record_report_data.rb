# Relatório Registros de conteúdos por áreas de conhecimento - Registros de conteúdo: uma linha por
# registro, com a data, as áreas de conhecimento, os conteúdos e, quando a configuração exibe, o
# registro das atividades.
class KnowledgeAreaContentRecordReportData < KnowledgeAreaContentsReportData
  def initialize(knowledge_area_content_records:, **args)
    super(records: knowledge_area_content_records, **args)

    @show_daily_activities = GeneralConfiguration.current.show_daily_activities_in_knowledge_area_content_record_report
  end

  private

  def title
    'Registros de conteúdos por áreas de conhecimento - Registros de conteúdo'
  end

  def preload_records(relation)
    relation.preload(
      :knowledge_areas,
      content_record: [{ classroom: :unity }, { content_records_contents: :content }]
    )
  end

  def record_classroom(record)
    record.content_record.classroom
  end

  # A largura da data e das áreas vai só nas células das linhas, como no Prawn: é a mínima da
  # coluna, que se alarga quando os conteúdos não ocupam a folha.
  def general_columns_spec
    columns = [
      { label: 'Data', body_width: DATE_COLUMN_WIDTH },
      { label: 'Áreas de conhecimento', body_width: KNOWLEDGE_AREAS_COLUMN_WIDTH },
      { label: contents_label }
    ]
    columns << { label: 'Registro das atividades' } if @show_daily_activities
    columns
  end

  # O registro sem conteúdo imprime a linha com a célula dos conteúdos vazia.
  def general_texts(record)
    content_record = record.content_record
    texts = [
      content_record.record_date.strftime('%d/%m/%Y'),
      knowledge_areas_text(record),
      content_record_contents(content_record).map(&:to_s).join(', ')
    ]
    texts << content_record.daily_activities_record.to_s if @show_daily_activities
    texts
  end

  # Áreas de conhecimento que ainda existem (a descartada fica de fora), pela ordem do cadastro.
  # A leitura do Prawn não tinha ordem definida: seguia a posição física da tabela no banco, que muda
  # quando uma área é editada.
  def knowledge_areas_text(record)
    record.knowledge_areas.sort_by(&:id).map(&:description).join(', ')
  end
end
