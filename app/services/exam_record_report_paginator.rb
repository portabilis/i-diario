# Distribui as linhas de cada bloco do registro de avaliações em páginas pela altura que elas
# ocupam no PDF, para a última linha de aluno ficar sempre acima da faixa do rodapé (legenda,
# observação de dependência e assinaturas).
#
# A altura de uma linha de aluno depende de quantas linhas o nome ocupa: o nome social vem em
# duas linhas, e um nome mais largo que a coluna quebra em mais uma. A altura do cabeçalho de
# coluna depende de quantas linhas o título da avaliação ocupa, e a do cabeçalho do relatório, de
# quantas linhas entidade, órgão e escola ocupam ao lado do brasão. As medidas abaixo repetem as do
# CSS de `exam_record_report/report.html.erb` e mudam junto com ele.
class ExamRecordReportPaginator
  # Limite de linhas por página mesmo quando sobra altura, o mesmo do relatório impresso.
  MAX_ROWS_BY_PAGE = 25

  # Área útil da página (A4 paisagem com 5mm de margem lateral e 5mm e 3mm em cima e embaixo).
  PAGE_WIDTH = 813.54
  PAGE_HEIGHT = 572.29

  # Faixa reservada ao rodapé na base da página, acima do topo da legenda ou da observação de
  # dependência; é o `padding-bottom` da `.page`.
  FOOTER_HEIGHT = 31.0
  FOOTER_WITH_DEPENDENCE_NOTE_HEIGHT = 46.0

  # Do topo da página à borda de cima da grade: a tabela de cabeçalho do relatório (turma, etapa,
  # disciplina), com 20pt do título, 58,56pt das quatro linhas e meia borda em cima e embaixo, mais
  # os 7,5pt até a grade. A altura vale enquanto entidade, órgão e escola ocupam até três linhas na
  # célula ao lado do brasão.
  REPORT_HEADER_HEIGHT = 86.56

  # As alturas das linhas da grade vão do meio de uma borda ao meio da seguinte; a metade de fora
  # da borda de cima e a da borda de baixo somam mais uma borda de 0,5pt em cada página.
  GRID_OUTER_BORDER_HEIGHT = 0.5

  # Célula de entidade, órgão e escola: 12pt em linhas de 15,37pt, com 10,5pt de padding e borda na
  # vertical, sobre as quatro linhas de 14,64pt que ela atravessa. O que passar dessas linhas aumenta
  # o cabeçalho.
  REPORT_HEADER_TEXT_CELL_WIDTH = 339.05
  REPORT_HEADER_TEXT_FONT_SIZE = 12
  REPORT_HEADER_TEXT_LINE_HEIGHT = 15.37
  REPORT_HEADER_TEXT_VERTICAL_SPACING = 10.5
  REPORT_HEADER_TEXT_ROWS_HEIGHT = 58.56

  # Larguras das colunas da grade e o que a borda e o padding horizontal descontam do texto.
  SEQUENCE_COLUMN_WIDTH = 15.8
  EXAM_COLUMN_WIDTH = 55.0
  EXAM_COLUMNS_COUNT = 10
  SIDE_COLUMN_WIDTH = 30.0
  CELL_HORIZONTAL_SPACING = 3.2

  # Padding vertical e borda de uma célula da grade.
  CELL_VERTICAL_SPACING = 4.0

  GRID_LINE_HEIGHT = 9.52
  STUDENT_NAME_LINE_HEIGHT = 9.25
  STUDENT_ROW_MIN_HEIGHT = 13.52
  FILLER_ROW_HEIGHT = 13.24

  # Detalhes do cabeçalho de coluna (data, peso ou nota máxima): o primeiro, os seguintes e um
  # detalhe vazio.
  FIRST_EXAM_DETAIL_HEIGHT = 7.65
  NEXT_EXAM_DETAIL_HEIGHT = 9.52
  EMPTY_EXAM_DETAIL_HEIGHT = 1.67

  RECOVERY_LOWEST_NOTE_TITLE = 'Rec. geral'.freeze

  # `report_header_texts` são as linhas da célula ao lado do brasão (entidade, órgão e escola), cada
  # uma começando numa linha nova.
  def initialize(display_header_on_all_pages:, show_recovery_lowest_note:, dependence_note:, report_header_texts:)
    @display_header_on_all_pages = display_header_on_all_pages
    @show_recovery_lowest_note = show_recovery_lowest_note
    @footer_height = dependence_note ? FOOTER_WITH_DEPENDENCE_NOTE_HEIGHT : FOOTER_HEIGHT
    @report_header_texts = report_header_texts
  end

  # Recebe os blocos de colunas (`exam_headers`, `empty_headers_count`, `rows`), na ordem do
  # relatório, e devolve as páginas com as linhas de cada uma e se ela imprime o cabeçalho do
  # relatório.
  def paginate(blocks)
    blocks.each_with_object([]) { |block, pages| paginate_block(block, pages) }
  end

  private

  def paginate_block(block, pages)
    head_row_height = head_row_height(block[:exam_headers])
    rows = block[:rows]

    until rows.empty?
      show_report_header = @display_header_on_all_pages || pages.empty?
      count = rows_fitting(rows, rows_area_height(show_report_header) - head_row_height)

      pages << block.slice(:exam_headers, :empty_headers_count)
                    .merge(rows: rows.first(count), show_report_header: show_report_header)

      rows = rows.drop(count)
    end
  end

  def rows_area_height(show_report_header)
    PAGE_HEIGHT - @footer_height - GRID_OUTER_BORDER_HEIGHT - (show_report_header ? report_header_height : 0)
  end

  def report_header_height
    @report_header_height ||= begin
      text_lines = @report_header_texts.sum { |text| report_header_line_counter.lines_count(text) }
      text_height = (text_lines * REPORT_HEADER_TEXT_LINE_HEIGHT) + REPORT_HEADER_TEXT_VERTICAL_SPACING

      REPORT_HEADER_HEIGHT + [text_height - REPORT_HEADER_TEXT_ROWS_HEIGHT, 0].max
    end
  end

  def report_header_line_counter
    ReportTextLineCounter.new(width: REPORT_HEADER_TEXT_CELL_WIDTH, size: REPORT_HEADER_TEXT_FONT_SIZE)
  end

  # Uma linha mais alta que a página inteira ainda sai sozinha numa página: a página cresce além
  # da folha e o rodapé, reservado no fluxo, desce junto, sem cobrir a linha.
  def rows_fitting(rows, available_height)
    used_height = 0
    count = 0

    rows.first(MAX_ROWS_BY_PAGE).each do |row|
      used_height += row_height(row)
      break if used_height.round(2) > available_height.round(2)

      count += 1
    end

    [count, 1].max
  end

  def row_height(row)
    return FILLER_ROW_HEIGHT if row[:filler]

    name_lines = row[:name_lines].sum { |line| name_line_counter.lines_count(line) }

    [STUDENT_ROW_MIN_HEIGHT, CELL_VERTICAL_SPACING + (name_lines * STUDENT_NAME_LINE_HEIGHT)].max
  end

  def head_row_height(exam_headers)
    contents = exam_headers.map { |exam_header| exam_header_height(exam_header) }
    contents << recovery_lowest_note_title_height if @show_recovery_lowest_note
    contents << GRID_LINE_HEIGHT

    CELL_VERTICAL_SPACING + contents.max
  end

  def exam_header_height(exam_header)
    title_lines = exam_header[:title].blank? ? 0 : exam_title_line_counter.lines_count(exam_header[:title])
    details_height = exam_header[:details].each_with_index.sum { |detail, index| exam_detail_height(detail, index) }

    (title_lines * GRID_LINE_HEIGHT) + details_height
  end

  def exam_detail_height(detail, index)
    return EMPTY_EXAM_DETAIL_HEIGHT if detail.blank?

    index.zero? ? FIRST_EXAM_DETAIL_HEIGHT : NEXT_EXAM_DETAIL_HEIGHT
  end

  # "Rec. geral" não cabe numa linha da coluna de 30pt e ocupa duas.
  def recovery_lowest_note_title_height
    side_column_title_counter.lines_count(RECOVERY_LOWEST_NOTE_TITLE) * GRID_LINE_HEIGHT
  end

  def name_line_counter
    @name_line_counter ||= ReportTextLineCounter.new(width: name_column_width - CELL_HORIZONTAL_SPACING)
  end

  def exam_title_line_counter
    @exam_title_line_counter ||= ReportTextLineCounter.new(
      width: EXAM_COLUMN_WIDTH - CELL_HORIZONTAL_SPACING,
      bold: true
    )
  end

  def side_column_title_counter
    @side_column_title_counter ||= ReportTextLineCounter.new(
      width: SIDE_COLUMN_WIDTH - CELL_HORIZONTAL_SPACING,
      bold: true
    )
  end

  # A coluna do nome ocupa o que sobra da largura depois das colunas fixas: número, avaliações,
  # média e, quando o relatório tem recuperação da menor nota, "Rec. geral".
  def name_column_width
    side_columns = @show_recovery_lowest_note ? 2 : 1

    PAGE_WIDTH - SEQUENCE_COLUMN_WIDTH - (EXAM_COLUMN_WIDTH * EXAM_COLUMNS_COUNT) - (SIDE_COLUMN_WIDTH * side_columns)
  end
end
