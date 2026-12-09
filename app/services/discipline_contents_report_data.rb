# Base dos relatórios Registros de conteúdos por disciplina: a identificação traz a disciplina e
# o título da coluna dos conteúdos é a tradução do registro de conteúdo por disciplina,
# customizável por rede.
class DisciplineContentsReportData < ContentsReportData
  private

  def identification_blocks
    classroom = record_classroom(@first_record)

    [
      [{ label: 'Unidade', value: classroom.unity.name, colspan: 2, width: 240 }],
      [{ label: 'Disciplina', value: @first_record.discipline.to_s },
       { label: 'Turma', value: classroom.description }],
      [{ label: 'Professor', value: @teacher.name }, { label: 'Período', value: period_text }]
    ]
  end

  def contents_label
    @contents_label ||= Translator.t('activerecord.attributes.discipline_content_record.contents')
  end
end
