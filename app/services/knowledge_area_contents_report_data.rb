# Base dos relatórios Registros de conteúdos por áreas de conhecimento: a identificação traz a
# unidade e a turma, o professor e o período, e o título da coluna dos conteúdos é a tradução do
# registro de conteúdo por áreas de conhecimento, customizável por rede.
class KnowledgeAreaContentsReportData < ContentsReportData
  DATE_COLUMN_WIDTH = 80
  KNOWLEDGE_AREAS_COLUMN_WIDTH = 150
  IDENTIFICATION_UNITY_WIDTH = 240

  private

  def identification_blocks
    classroom = record_classroom(@first_record)

    [
      [{ label: 'Unidade', value: classroom.unity.name, width: IDENTIFICATION_UNITY_WIDTH },
       { label: 'Turma', value: classroom.description }],
      [{ label: 'Professor', value: @teacher.name }, { label: 'Período', value: period_text }]
    ]
  end

  def contents_label
    @contents_label ||= Translator.t('activerecord.attributes.knowledge_area_content_record.contents')
  end
end
