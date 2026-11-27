# Distribui as linhas de aluno de cada bloco de colunas do registro de frequência em páginas pela
# altura que elas ocupam no PDF, para a última linha ficar sempre acima da faixa do rodapé
# (observações, aviso de dependência, legenda e assinaturas).
#
# A altura de uma linha de aluno depende de quantas linhas o nome ocupa: o nome social vem em duas
# linhas, e um nome mais largo que a coluna quebra em mais uma. As medidas abaixo repetem as do CSS
# de `attendance_record_report/report.html.erb` e mudam junto com ele.
class AttendanceRecordReportPaginator
  # Limite de alunos por página mesmo quando sobra altura.
  MAX_ROWS_BY_PAGE = 29

  # Área útil da página (A4 paisagem com 5mm de margem): a altura é a da `.page`.
  PAGE_WIDTH = 813.54
  PAGE_HEIGHT = 564.09

  # Do topo da página ao topo da grade, com e sem a tabela de cabeçalho do relatório. A altura com o
  # cabeçalho vale enquanto entidade, órgão e escola ocupam até três linhas na célula ao lado do brasão.
  REPORT_HEADER_HEIGHT = 85.08
  GRID_MARGIN_TOP = 8.0

  # Célula de entidade, órgão e escola: 12pt em linhas de 13,5pt, com 4pt de espaçamento vertical,
  # sobre as quatro linhas de 14pt que ela atravessa. O que passar dessas linhas aumenta o cabeçalho.
  # A largura da célula é a da coluna da entidade (`AttendanceRecordReportHeaderLayout`) sem a borda.
  REPORT_HEADER_TEXT_BORDER_WIDTH = 0.5
  REPORT_HEADER_TEXT_FONT_SIZE = 12
  REPORT_HEADER_TEXT_LINE_HEIGHT = 13.5
  REPORT_HEADER_TEXT_VERTICAL_SPACING = 4.0
  REPORT_HEADER_TEXT_ROWS_HEIGHT = 56.0

  # Células de turma, disciplina e professor do cabeçalho: 10pt em linhas de 11pt. Cada linha além da
  # primeira aumenta a linha da tabela. A largura útil é a da coluna, calculada pela
  # `AttendanceRecordReportHeaderLayout`, sem o espaçamento lateral e a borda.
  REPORT_HEADER_VALUE_FONT_SIZE = 10
  REPORT_HEADER_VALUE_LINE_HEIGHT = 11.0
  REPORT_HEADER_VALUE_HORIZONTAL_SPACING = 6.5
  # O texto além da segunda linha é cortado, então a célula nunca passa disso.
  REPORT_HEADER_VALUE_MAX_LINES = 2

  # As três linhas do cabeçalho da grade (aula, dia e mês) e a linha de "Aulas dadas".
  GRID_HEAD_HEIGHT = 39.5
  CLASSES_GIVEN_ROW_HEIGHT = 13.25

  STUDENT_NAME_LINE_HEIGHT = 9.25
  STUDENT_ROW_VERTICAL_SPACING = 4.0

  # Distância da base da página até o topo de cada texto do rodapé: a legenda, a faixa de
  # observações (só na última página) e o aviso de dependência, que fica acima da faixa quando
  # ela é impressa. A segunda assinatura do professor sobe todos eles.
  LEGEND_TOP = 30.0
  EXTRA_SCHOOL_EVENTS_TOP = 50.0
  DEPENDENCE_NOTE_TOP = 54.2
  DEPENDENCE_NOTE_ABOVE_EXTRA_SCHOOL_EVENTS_TOP = 59.2
  SECOND_TEACHER_SIGNATURE_OFFSET = 24.0
  FOOTER_GAP = 1.5

  # Larguras das colunas da grade. A célula do nome ocupa a coluna do nome e a dos rótulos (aula,
  # dia e mês), que divide com a coluna de percentual o que sobra da largura; o texto desconta o
  # espaçamento lateral e a borda.
  SEQUENCE_COLUMN_WIDTH = 20.0
  NAME_COLUMN_WIDTH = 140.0
  DAY_COLUMN_WIDTH = 13.0
  ABSENCES_COLUMN_WIDTH = 30.0
  NAME_CELL_HORIZONTAL_SPACING = 3.15

  # `report_header_texts` são as linhas da célula ao lado do brasão (entidade, órgão e escola), cada uma
  # começando numa linha nova. `report_header_values` traz `classroom_description`, `year`, `period`,
  # `discipline` e `teacher_name`, os textos das células de valor do cabeçalho.
  def initialize(display_header_on_all_pages:, show_percentage:, second_teacher_signature:, dependence_note:,
                 extra_school_events_band:, report_header_texts:, report_header_values: {})
    @display_header_on_all_pages = display_header_on_all_pages
    @show_percentage = show_percentage
    @second_teacher_signature = second_teacher_signature
    @dependence_note = dependence_note
    @extra_school_events_band = extra_school_events_band
    @report_header_texts = report_header_texts
    @report_header_values = report_header_values
  end

  # Recebe os blocos de colunas (`rows` e o que mais a página do bloco imprime), na ordem do
  # relatório, e devolve as páginas: o bloco, as linhas de cada uma, se é a última página do
  # relatório (que imprime "Aulas dadas" e a faixa de observações) e a altura da faixa do rodapé.
  # Um bloco sem alunos ocupa uma página sem linhas.
  def paginate(blocks)
    blocks.each_with_index.each_with_object([]) do |(block, index), pages|
      paginate_block(block, pages, last_block: index == blocks.size - 1)
    end
  end

  def footer_height(extra_school_events_band: false)
    top = if @dependence_note
      extra_school_events_band ? DEPENDENCE_NOTE_ABOVE_EXTRA_SCHOOL_EVENTS_TOP : DEPENDENCE_NOTE_TOP
    else
      extra_school_events_band ? EXTRA_SCHOOL_EVENTS_TOP : LEGEND_TOP
    end

    top + (@second_teacher_signature ? SECOND_TEACHER_SIGNATURE_OFFSET : 0) + FOOTER_GAP
  end

  private

  def paginate_block(block, pages, last_block:)
    rows = block[:rows]

    loop do
      count, last_page = page_rows_count(rows, show_report_header: @display_header_on_all_pages || pages.empty?,
                                               last_block: last_block)

      pages << build_page(block, rows.first(count), last_page)

      rows = rows.drop(count)
      break if rows.empty?
    end
  end

  def build_page(block, rows, last_page)
    {
      block: block,
      rows: rows,
      last_page: last_page,
      footer_height: footer_height(extra_school_events_band: last_page && @extra_school_events_band)
    }
  end

  # A última página reserva também a linha de "Aulas dadas" e a faixa de observações. Quando as
  # linhas que restam não cabem nela, a página atual leva todas as que couberem menos uma, e a
  # última fica para a página seguinte.
  def page_rows_count(rows, show_report_header:, last_block:)
    return [0, last_block] if rows.empty?

    if last_block
      last_page_count = rows_fitting(rows, rows_area_height(show_report_header, last_page: true))
      return [rows.size, true] if last_page_count == rows.size
    end

    count = rows_fitting(rows, rows_area_height(show_report_header, last_page: false))
    count = [count, rows.size - 1].min if last_block

    [count, false]
  end

  def rows_area_height(show_report_header, last_page:)
    PAGE_HEIGHT -
      (show_report_header ? report_header_height : GRID_MARGIN_TOP) -
      GRID_HEAD_HEIGHT -
      footer_height(extra_school_events_band: last_page && @extra_school_events_band) -
      (last_page ? CLASSES_GIVEN_ROW_HEIGHT : 0)
  end

  def report_header_height
    @report_header_height ||= begin
      text_lines = @report_header_texts.sum { |text| report_header_line_counter.lines_count(text) }
      text_height = (text_lines * REPORT_HEADER_TEXT_LINE_HEIGHT) + REPORT_HEADER_TEXT_VERTICAL_SPACING

      rows_height = REPORT_HEADER_TEXT_ROWS_HEIGHT + report_header_values_extra_height

      REPORT_HEADER_HEIGHT - REPORT_HEADER_TEXT_ROWS_HEIGHT + [text_height, rows_height].max
    end
  end

  # Altura que as linhas de turma e de disciplina/professor ganham quando o nome não cabe em uma linha.
  def report_header_values_extra_height
    classroom_lines = value_lines(:classroom_description, header_layout.classroom_width)
    discipline_lines = [value_lines(:discipline, header_layout.discipline_width),
                        value_lines(:teacher_name, header_layout.teacher_width)].max

    ((classroom_lines - 1) + (discipline_lines - 1)) * REPORT_HEADER_VALUE_LINE_HEIGHT
  end

  def value_lines(key, cell_width)
    lines = ReportTextLineCounter.new(
      width: cell_width - REPORT_HEADER_VALUE_HORIZONTAL_SPACING, size: REPORT_HEADER_VALUE_FONT_SIZE
    ).lines_count(@report_header_values[key])

    [lines, REPORT_HEADER_VALUE_MAX_LINES].min
  end

  def report_header_line_counter
    ReportTextLineCounter.new(
      width: header_layout.entity_width - REPORT_HEADER_TEXT_BORDER_WIDTH, size: REPORT_HEADER_TEXT_FONT_SIZE
    )
  end

  def header_layout
    @header_layout ||= AttendanceRecordReportHeaderLayout.new(
      entity_texts: @report_header_texts,
      classroom: @report_header_values[:classroom_description], year: @report_header_values[:year],
      period: @report_header_values[:period], discipline: @report_header_values[:discipline],
      teacher: @report_header_values[:teacher_name]
    )
  end

  # Uma linha mais alta que a página inteira ainda sai sozinha numa página: a página cresce além
  # da folha e o rodapé, reservado no fluxo, desce junto, sem cobrir a linha.
  def rows_fitting(rows, available_height)
    used_height = 0
    fitting_rows = rows.first(MAX_ROWS_BY_PAGE).take_while do |row|
      used_height += row_height(row)
      used_height.round(2) <= available_height.round(2)
    end

    [fitting_rows.size, 1].max
  end

  # O nome chega com uma quebra antes do nome de registro, e o aluno em dependência leva um
  # asterisco na frente, como a view imprime.
  def row_height(row)
    name_lines = "#{'* ' if row[:dependence]}#{row[:name]}".split(/\s*\n\s*/)
    lines_count = name_lines.sum { |line| name_line_counter.lines_count(line) }

    STUDENT_ROW_VERTICAL_SPACING + (lines_count * STUDENT_NAME_LINE_HEIGHT)
  end

  def name_line_counter
    @name_line_counter ||= ReportTextLineCounter.new(width: name_cell_width - NAME_CELL_HORIZONTAL_SPACING)
  end

  def name_cell_width
    free_width = PAGE_WIDTH - SEQUENCE_COLUMN_WIDTH - NAME_COLUMN_WIDTH -
                 (DAY_COLUMN_WIDTH * AttendanceRecordReportData::COLUMNS_BY_PAGE_COUNT) - ABSENCES_COLUMN_WIDTH
    auto_columns = @show_percentage ? 2 : 1

    NAME_COLUMN_WIDTH + (free_width / auto_columns)
  end
end
