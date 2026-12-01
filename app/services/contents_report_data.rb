# Base dos relatórios Registros de conteúdos (registros de conteúdo e planos de aula, por
# disciplina e por áreas de conhecimento): monta o relatório já paginado e posicionado, para a
# view só desenhar. O relatório impresso é uma tabela do Prawn que flui pelas páginas; aqui a
# mesma paginação é refeita com as regras do prawn-table (altura de linha, quebra de página,
# cabeçalho repetido, zebra), e cada elemento sai com a posição em pontos a partir do canto
# superior esquerdo da folha.
#
# O cabeçalho, a identificação e o rodapé vêm da PositionedReportData. A subclasse informa o
# título, carrega os registros, descreve a tabela de identificação (`identification_blocks`) e a
# de informações gerais: as colunas (`general_columns_spec`) e os textos de cada registro
# (`general_texts`, ou `general_text_rows` quando o registro ocupa mais de uma linha).
class ContentsReportData < PositionedReportData
  MIN_SPLIT_LINES = 2
  SIGNATURE_GAP = 30
  CONTENT_PADDING = [5, 5, 5, 5].freeze
  SIGNATURE_WIDTH = 260
  SIGNATURE_LINE = '______________________________________________'.freeze

  def initialize(entity_configuration:, date_start:, date_end:, records:, teacher:)
    super(entity_configuration: entity_configuration)
    @date_start = date_start
    @date_end = date_end
    @relation = records
    @teacher = teacher
  end

  def call
    load_records
    super
  end

  private

  # --- definidos pela subclasse ----------------------------------------------------------------

  # Relação dos registros com as associações que o relatório lê já carregadas.
  def preload_records(_relation)
    raise NotImplementedError
  end

  # Turma do registro, de onde saem a unidade e a turma do cabeçalho e da identificação.
  def record_classroom(_record)
    raise NotImplementedError
  end

  # Colunas da tabela de informações gerais: { label:, header_width:, body_width:, cell_width: }.
  # `cell_width` é a largura que o Prawn fixa no cabeçalho e nas células da coluna, e a coluna fica
  # com ela; `header_width` e `body_width` são a largura fixada só no cabeçalho ou só nas células
  # das linhas, e a coluna toma essa largura como mínima e se alarga com a sobra (nil quando não há).
  def general_columns_spec
    raise NotImplementedError
  end

  # Textos de um registro, um por coluna.
  def general_texts(_record)
    raise NotImplementedError
  end

  # Linhas da tabela de informações gerais que o registro ocupa, cada uma com os textos das
  # colunas. Por padrão é uma linha por registro; a subclasse que imprime uma linha por item do
  # registro sobrescreve este método.
  def general_text_rows(record)
    [general_texts(record)]
  end

  def header_unity_name
    record_classroom(@first_record).unity.name
  end

  # --- carga -----------------------------------------------------------------------------------

  def load_records
    @records = preload_records(@relation).to_a
    @first_record = @records.first
  end

  # --- paginação ---------------------------------------------------------------------------

  def build_pages
    new_page(first: true)

    identification
    @cursor += GAP
    general_information
    signatures
  end

  def general_information
    title = full_width_title('Informações gerais')
    start_table(title[:height])
    draw_row(title)
    @cursor += title[:height]

    columns = general_columns
    head = general_head_row(columns)
    rows = general_text_rows_of_records.map { |texts| general_row(texts, columns) }
    rows = rows.map { |row| taller_than_page?(row, head) ? without_blank_line_runs(row) : row }
    start_table(head[:height] + (rows.first ? first_segment_height(rows.first) : 0))
    flow_rows(head, rows)
  end

  # Linha que não cabe no que resta da página é dividida: começa onde está e continua nas
  # páginas seguintes, com o cabeçalho das colunas repetido, sem perder texto. Ela só vai inteira
  # para a página seguinte quando ali não cabem MIN_SPLIT_LINES linhas dela, ou quando é curta
  # demais para dividir; aí a zebra recomeça pela cor cinza.
  def flow_rows(head, rows)
    draw_head(head)
    gray = true

    rows.each do |row|
      unless row[:height] < space_left || splittable_here?(row)
        new_page_with_head(head)
        gray = true
      end

      background = gray ? ZEBRA_COLOR : nil
      row[:height] < space_left ? place_row(row, background) : place_split_row(row, head, background)
      gray = !gray
    end
  end

  # O Prawn corta a linha mais alta que uma página na altura da página. Aqui ela é dividida entre
  # páginas, e uma sequência longa de linhas em branco ocuparia páginas só com a grade: nessa
  # linha cada sequência de linhas em branco vira uma linha em branco só. A linha que cabe numa
  # página mantém as linhas em branco, como no Prawn.
  def taller_than_page?(row, head)
    row_lines(row) > lines_fitting(frame_height - head[:height])
  end

  def without_blank_line_runs(row)
    cells = row[:cells].map do |cell|
      lines = single_blank_lines(cell[:lines])
      padding = cell[:padding]
      height = @layout.text_height(lines.size, cell[:size], cell[:style]) + padding[0] + padding[2]
      cell.merge(lines: lines, height: height)
    end

    { height: @layout.row_height(cells), cells: cells }
  end

  def single_blank_lines(lines)
    lines.each_with_object([]) do |line, kept|
      kept << line unless blank_line?(line) && kept.any? && blank_line?(kept.last)
    end
  end

  def blank_line?(line)
    @layout.drawable(line).strip.empty?
  end

  def draw_head(head)
    draw_row(head)
    @cursor += head[:height]
  end

  def new_page_with_head(head)
    new_page
    draw_head(head)
  end

  def place_row(row, background)
    draw_row(row, background: background)
    @cursor += row[:height]
  end

  def splittable_here?(row)
    row_lines(row) > MIN_SPLIT_LINES && lines_fitting(space_left) >= MIN_SPLIT_LINES
  end

  def row_lines(row)
    row[:cells].map { |cell| cell[:lines].size }.max
  end

  # Cada pedaço leva as linhas de texto que cabem até o fim da página, sem deixar uma linha
  # sozinha para a página seguinte; a data da primeira coluna sai só no primeiro, e as outras
  # células de uma linha só, como a segunda data, terminam nele.
  def place_split_row(row, head, background)
    first_line = 0
    total_lines = row_lines(row)

    while first_line < total_lines
      count = lines_fitting(space_left)
      count -= 1 if count > MIN_SPLIT_LINES && total_lines - first_line - count == 1
      if count.zero?
        new_page_with_head(head)
        # Cabeçalho do relatório mais alto que a página: nenhuma página teria espaço para o texto.
        raise Prawn::Errors::CannotFit if lines_fitting(space_left).zero?

        next
      end

      place_row(row_segment(row, first_line, count), background)
      first_line += count
      new_page_with_head(head) if first_line < total_lines
    end
  end

  def row_segment(row, first_line, count)
    cells = row[:cells].map { |cell| cell.merge(lines: Array(cell[:lines][first_line, count])) }
    cells.first[:lines] = [] unless first_line.zero?
    lines = cells.map { |cell| cell[:lines].size }.max
    height = (lines * @layout.line_height(10)) + CONTENT_PADDING[0] + CONTENT_PADDING[2]

    { height: height, cells: cells }
  end

  # Linhas de corpo 10 que cabem numa linha de tabela que precisa ser menor que o espaço.
  def lines_fitting(space)
    available = space - CONTENT_PADDING[0] - CONTENT_PADDING[2] - FLOAT_PRECISION
    [(available / @layout.line_height(10)).floor, 0].max
  end

  # Altura que precisa caber para a tabela começar na página: a linha inteira, ou o primeiro
  # pedaço quando ela pode ser dividida.
  def first_segment_height(row)
    return row[:height] if row_lines(row) <= MIN_SPLIT_LINES

    (MIN_SPLIT_LINES * @layout.line_height(10)) + CONTENT_PADDING[0] + CONTENT_PADDING[2]
  end

  # As assinaturas vão para a página seguinte quando o traço e o rótulo não cabem inteiros.
  def signatures
    new_page if space_left < SIGNATURE_GAP + @layout.text_height(2, 10, :normal)
    @cursor += SIGNATURE_GAP

    [[0, 'Professor(a)'], [306, 'Coordenador(a)/diretor(a)']].each do |left, label|
      lines = @layout.wrapper(10).lines("#{SIGNATURE_LINE}\n#{label}", width: SIGNATURE_WIDTH)
      @layout.add_text(x: left, baseline: @cursor + (ASCENDER * 10), width: SIGNATURE_WIDTH, lines: lines, size: 10,
                       align: :center)
    end
  end

  # --- tabelas -------------------------------------------------------------------------------

  def general_columns
    fixed_widths = general_columns_spec.each_with_index.select { |spec, _| spec[:cell_width] }
                                       .map { |spec, index| [index, spec[:cell_width]] }.to_h
    widths = PositionedLayout::ColumnWidths.call(
      general_column_cells, table_width: BOUNDS_WIDTH, fixed_widths: fixed_widths
    )
    widths.map { |width| { width: width } }.tap do |columns|
      columns.each_with_index { |column, index| column[:x] = widths.first(index).sum }
    end
  end

  def general_head_row(columns)
    cells = general_columns_spec.map { |spec| spec[:label] }.each_with_index.map do |label, index|
      @layout.positioned_cell(label, x: columns[index][:x], width: columns[index][:width], size: 8, style: :bold,
                                     padding: COLUMN_HEADER_PADDING, borders: 'LRT')
    end

    { height: @layout.row_height(cells), cells: cells }
  end

  def general_row(texts, columns)
    cells = texts.each_with_index.map do |text, index|
      @layout.positioned_cell(text, x: columns[index][:x], width: columns[index][:width], size: 10, style: :normal,
                                    padding: CONTENT_PADDING, borders: 'LRTB')
    end

    { height: @layout.row_height(cells), cells: cells }
  end

  # Células da tabela de informações gerais, na forma que o cálculo de larguras usa. A largura que
  # o Prawn fixa só no cabeçalho vai na célula do cabeçalho, a fixa só nas linhas vai em cada
  # célula das linhas, e a fixa na coluna inteira, em `fixed_widths`.
  def general_column_cells
    head = general_columns_spec.map do |spec|
      [spec[:label], 8, :bold, COLUMN_HEADER_PADDING, spec[:header_width]].compact
    end
    specs = general_columns_spec
    rows = general_text_rows_of_records.map do |texts|
      texts.each_with_index.map { |text, index| general_body_cell(text, specs[index]) }
    end

    [head] + rows
  end

  # A largura só entra quando a coluna a fixa: o texto pode ser nil, e o cálculo de larguras o
  # mede como texto vazio.
  def general_body_cell(text, spec)
    cell = [text, 10, :normal, CONTENT_PADDING]
    spec[:body_width] ? cell + [spec[:body_width]] : cell
  end

  def general_text_rows_of_records
    @general_text_rows_of_records ||= @records.flat_map { |record| general_text_rows(record) }
  end

  # --- textos --------------------------------------------------------------------------------

  # Conteúdos do plano de aula na posição em que foram ordenados, com o vínculo mais antigo
  # primeiro no empate; vínculo sem posição vai para o fim, como o NULL na ordenação do banco.
  # Lê os vínculos que o `preload_records` da subclasse carregou (`contents_lesson_plans: :content`);
  # sem esse preload, faz uma consulta por plano.
  def lesson_plan_contents(lesson_plan)
    lesson_plan.contents_lesson_plans
               .sort_by { |link| [link.position.nil? ? 1 : 0, link.position.to_i, link.id] }
               .map(&:content).compact
  end

  # Conteúdos do registro de conteúdo na ordem em que foram vinculados a ele (id do vínculo).
  # Lê os vínculos que o `preload_records` da subclasse carregou (`content_records_contents: :content`);
  # sem esse preload, faz uma consulta por registro.
  def content_record_contents(content_record)
    content_record.content_records_contents.sort_by(&:id).map(&:content).compact
  end

  def period_text
    @date_start == '' || @date_end == '' ? '-' : "#{@date_start} a #{@date_end}"
  end
end
