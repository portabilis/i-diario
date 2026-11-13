# Relatório Registros de conteúdos por áreas de conhecimento - Planos de aula: uma linha por
# conteúdo de cada plano, com as datas inicial e final do plano e as áreas de conhecimento.
class KnowledgeAreaLessonPlanReportData < ContentsReportData
  DATE_COLUMN_WIDTH = 80
  KNOWLEDGE_AREAS_COLUMN_WIDTH = 150
  IDENTIFICATION_UNITY_WIDTH = 240

  def initialize(knowledge_area_lesson_plans:, **args)
    super(records: knowledge_area_lesson_plans, **args)
  end

  private

  def title
    'Registros de conteúdos por áreas de conhecimento - Planos de aula'
  end

  def preload_records(relation)
    relation.preload(
      knowledge_area_lesson_plan_knowledge_areas: :knowledge_area,
      lesson_plan: [{ classroom: :unity }, { contents_lesson_plans: :content }]
    )
  end

  def record_classroom(record)
    record.lesson_plan.classroom
  end

  def identification_blocks
    classroom = record_classroom(@first_record)

    [
      [{ label: 'Unidade', value: classroom.unity.name, width: IDENTIFICATION_UNITY_WIDTH },
       { label: 'Turma', value: classroom.description }],
      [{ label: 'Professor', value: @teacher.name }, { label: 'Período', value: period_text }]
    ]
  end

  # A largura das três primeiras colunas vai só nas células das linhas, como no Prawn: é a mínima da
  # coluna, que se alarga quando os conteúdos não ocupam a folha.
  def general_columns_spec
    [
      { label: 'Data inicial', body_width: DATE_COLUMN_WIDTH },
      { label: 'Data final', body_width: DATE_COLUMN_WIDTH },
      { label: 'Áreas de conhecimento', body_width: KNOWLEDGE_AREAS_COLUMN_WIDTH },
      { label: contents_label }
    ]
  end

  # Cada conteúdo do plano ocupa uma linha, que repete as datas e as áreas do plano; plano sem
  # conteúdo não imprime linha.
  def general_text_rows(record)
    lesson_plan = record.lesson_plan
    start_at = lesson_plan.start_at.strftime('%d/%m/%Y')
    end_at = lesson_plan.end_at.strftime('%d/%m/%Y')
    knowledge_areas = knowledge_areas_text(record)

    lesson_plan_contents(lesson_plan).map { |content| [start_at, end_at, knowledge_areas, content.to_s] }
  end

  # Áreas de conhecimento que ainda existem (a descartada fica de fora), pela ordem do cadastro.
  def knowledge_areas_text(record)
    record.knowledge_area_lesson_plan_knowledge_areas
          .map(&:knowledge_area).compact.sort_by(&:id).map(&:description).join(', ')
  end

  # O título da coluna dos conteúdos é a tradução do registro de conteúdo por áreas de
  # conhecimento, customizável por rede.
  def contents_label
    @contents_label ||= Translator.t('activerecord.attributes.knowledge_area_content_record.contents')
  end
end
