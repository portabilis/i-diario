# Monta o relatório Registros de conteúdos por disciplina já paginado e posicionado, para a view
# só desenhar. O relatório impresso é uma tabela do Prawn que flui pelas páginas; aqui a mesma
# paginação é refeita com as regras do prawn-table (altura de linha, quebra de página, cabeçalho
# repetido, zebra), e cada elemento sai com a posição em pontos a partir do canto superior
# esquerdo da folha.
class DisciplineContentRecordReportData
  PAGE_WIDTH = 595.28
  PAGE_HEIGHT = 841.89
  MARGIN = 5 / 25.4 * 72
  BOUNDS_WIDTH = PAGE_WIDTH - (2 * MARGIN)
  BOUNDS_HEIGHT = PAGE_HEIGHT - (2 * MARGIN)
  GAP = 8
  FOOTER_SPACE = 10
  MIN_SPLIT_LINES = 2
  SIGNATURE_GAP = 30
  # O visualizador de PDF do Chrome desenha a folha A4 em 100% com um número inteiro de pixels,
  # arredondando para baixo os 793,7 x 1122,5 da conta a 96 dpi: 793 x 1122. O pixel da folha é
  # esse tamanho dividido pela quantidade de pixels, diferente na largura e na altura.
  PAGE_PIXELS_WIDE = 793
  PAGE_PIXELS_HIGH = 1122
  PIXEL_WIDTH = PAGE_WIDTH / PAGE_PIXELS_WIDE
  PIXEL_HEIGHT = PAGE_HEIGHT / PAGE_PIXELS_HIGH
  GRID_LINE_WIDTH = 0.75

  TITLE = 'Registros de conteúdos por disciplina - Registros de conteúdo'.freeze
  ZEBRA_COLOR = '#DEDEDE'.freeze
  DATE_COLUMN_WIDTH = 60
  CONTENT_PADDING = [5, 5, 5, 5].freeze
  COLUMN_HEADER_PADDING = [2, 2, 4, 4].freeze
  VALUE_PADDING = [0, 2, 4, 4].freeze
  TITLE_HEIGHT = 20
  LOGO_FIT = 50
  LOGO_COLUMN_WIDTH = 70
  ENTITY_PADDING = [6, 0, 8, 0].freeze
  ENTITY_LEADING = 1.5
  SIGNATURE_WIDTH = 260
  SIGNATURE_LINE = '______________________________________________'.freeze

  # Proporções da Helvetica (AFM) usadas pelo Prawn. Nesta versão do Prawn o descendente é
  # positivo: a altura da linha é ascendente + descendente + entrelinha.
  ASCENDER = 0.718
  DESCENDER = 0.207
  LINE_GAP = { normal: 0.231, bold: 0.265 }.freeze

  # Proporções da fonte que o motor de PDF embute no lugar da Helvetica (Liberation Sans, mesma
  # largura de caracteres). Servem para converter a linha de base do Prawn no topo da caixa de
  # linha do CSS.
  EMBEDDED_ASCENT = 0.905
  EMBEDDED_DESCENT = 0.212

  # Corpo da fonte do documento Prawn quando nenhum é definido.
  DOCUMENT_FONT_SIZE = 12

  # Folga que o Prawn usa ao comparar alturas.
  FLOAT_PRECISION = 1.0e-9
  TEXT_BOX_TOLERANCE = 1.0e-4

  def self.call(**args)
    new(**args).call
  end

  def initialize(entity_configuration:, date_start:, date_end:, discipline_content_records:, teacher:)
    @entity_configuration = entity_configuration
    @date_start = date_start
    @date_end = date_end
    @discipline_content_records = discipline_content_records
    @teacher = teacher

    configuration = GeneralConfiguration.current
    @header_on_all_pages = configuration.display_header_on_all_reports_pages
    @show_daily_activities = configuration.display_daily_activies_log
    @wrappers = {}
  end

  def call
    load_records
    build_pages

    {
      pages: @pages.each_with_index.map { |page, index| finish_page(page, index) },
      logo_src: @header_table[:logo] && @header_table[:logo][:src]
    }
  end

  private

  def load_records
    @records = @discipline_content_records.preload(
      discipline: :knowledge_area,
      content_record: [{ classroom: :unity }, { content_records_contents: :content }]
    ).to_a
    @first_record = @records.first
  end

  # --- paginação ---------------------------------------------------------------------------

  def build_pages
    @header_table = header_table
    @pages = []
    new_page(first: true)

    identification
    @cursor += GAP
    general_information
    signatures
  end

  # Com o cabeçalho em todas as páginas, o conteúdo fica numa caixa abaixo dele que termina 10pt
  # acima da margem inferior; sem, o conteúdo usa a página inteira a partir da segunda.
  def new_page(first: false)
    page = { rects: [], texts: [], images: [] }
    @pages << page
    @page = page

    draw_header_table if first || @header_on_all_pages

    @cursor = first || @header_on_all_pages ? content_top : 0
  end

  def content_top
    @header_table[:height] + GAP
  end

  # O conteúdo termina FOOTER_SPACE acima da margem inferior, onde ficam a data de emissão e o
  # número da página.
  def flow_bottom
    BOUNDS_HEIGHT - FOOTER_SPACE
  end

  # Altura da área em que o conteúdo é montado.
  def frame_height
    flow_bottom - (@header_on_all_pages ? content_top : 0)
  end

  def space_left
    flow_bottom - @cursor
  end

  # Regra de início de tabela do prawn-table: no topo da área a tabela começa ali mesmo; senão
  # precisa caber o cabeçalho e a primeira linha, e vai inteira para a página seguinte se não
  # couber.
  def start_table(needed_height)
    at_top = frame_height < space_left + FLOAT_PRECISION
    new_page if !at_top && !(needed_height < space_left + FLOAT_PRECISION)
  end

  def identification
    table = identification_table
    table[:rows].each do |row|
      draw_row(row)
      @cursor += row[:height]
    end
  end

  def general_information
    title = full_width_title('Informações gerais')
    start_table(title[:height])
    draw_row(title)
    @cursor += title[:height]

    columns = general_columns
    head = general_head_row(columns)
    rows = @records.map { |record| general_row(record, columns) }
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
      cell.merge(lines: lines, height: text_height(lines.size, cell[:size], cell[:style]) + padding[0] + padding[2])
    end

    { height: row_height(cells), cells: cells }
  end

  def single_blank_lines(lines)
    lines.each_with_object([]) do |line, kept|
      kept << line unless blank_line?(line) && kept.any? && blank_line?(kept.last)
    end
  end

  def blank_line?(line)
    drawable(line).strip.empty?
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
  # sozinha para a página seguinte; a data sai só no primeiro.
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
    height = (cells.map { |cell| cell[:lines].size }.max * line_height(10)) + CONTENT_PADDING[0] + CONTENT_PADDING[2]

    { height: height, cells: cells }
  end

  # Linhas de corpo 10 que cabem numa linha de tabela que precisa ser menor que o espaço.
  def lines_fitting(space)
    available = space - CONTENT_PADDING[0] - CONTENT_PADDING[2] - FLOAT_PRECISION
    [(available / line_height(10)).floor, 0].max
  end

  # Altura que precisa caber para a tabela começar na página: a linha inteira, ou o primeiro
  # pedaço quando ela pode ser dividida.
  def first_segment_height(row)
    return row[:height] if row_lines(row) <= MIN_SPLIT_LINES

    (MIN_SPLIT_LINES * line_height(10)) + CONTENT_PADDING[0] + CONTENT_PADDING[2]
  end

  # As assinaturas vão para a página seguinte quando o traço e o rótulo não cabem inteiros.
  def signatures
    new_page if space_left < SIGNATURE_GAP + text_height(2, 10, :normal)
    @cursor += SIGNATURE_GAP

    [[0, 'Professor(a)'], [306, 'Coordenador(a)/diretor(a)']].each do |left, label|
      lines = wrapper(10).lines("#{SIGNATURE_LINE}\n#{label}", width: SIGNATURE_WIDTH)
      add_text(x: left, baseline: @cursor + (ASCENDER * 10), width: SIGNATURE_WIDTH, lines: lines, size: 10,
               align: :center)
    end
  end

  def finish_page(page, index)
    add_text(page: page, x: 0, baseline: BOUNDS_HEIGHT, width: BOUNDS_WIDTH, size: 8,
             lines: ["Data e hora: #{Time.zone.now.strftime('%d/%m/%Y %H:%M')}"])
    add_text(page: page, x: BOUNDS_WIDTH - 150, baseline: BOUNDS_HEIGHT - 6 + (ASCENDER * 8), width: 150, size: 8,
             align: :right, lines: ["Página #{index + 1} de #{@pages.size}"])
    backgrounds = page[:rects].select { |rect| rect[:background] }.map { |rect| snapped_rect(rect) }
    page.merge(rects: backgrounds, lines: grid_lines(page[:rects]))
  end

  # Bordas das células como segmentos de 1px, cada um uma vez só e sobre a grade de pixels, como a
  # borda de 1px das tabelas dos demais relatórios no motor. Linha em posição fracionária, ou
  # repetida pela célula vizinha, sai mais grossa ou mais fina conforme onde cai no visualizador.
  def grid_lines(rects)
    rects.flat_map { |rect| rect_sides(snapped_rect(rect)) }.uniq
  end

  def rect_sides(rect)
    left = rect[:x]
    top = rect[:y]
    right = left + rect[:width]
    bottom = top + rect[:height]
    sides = { 'T' => [left, top, right, top], 'B' => [left, bottom, right, bottom],
              'L' => [left, top, left, bottom], 'R' => [right, top, right, bottom] }

    sides.values_at(*rect[:borders].chars)
  end

  # Retângulo com as bordas no centro do pixel mais próximo; o fundo vai de linha a linha.
  def snapped_rect(rect)
    left = pixel_center(rect[:x], PIXEL_WIDTH)
    top = pixel_center(rect[:y], PIXEL_HEIGHT)
    right = pixel_center(rect[:x] + rect[:width], PIXEL_WIDTH)
    bottom = pixel_center(rect[:y] + rect[:height], PIXEL_HEIGHT)

    rect.merge(x: left, y: top, width: (right - left).round(4), height: (bottom - top).round(4))
  end

  def pixel_center(value, pixel)
    ((((value / pixel) - 0.5).round + 0.5) * pixel).round(4)
  end

  # --- tabelas -------------------------------------------------------------------------------

  def header_table
    logo_column = prawn_header_logo_column
    entity_width = BOUNDS_WIDTH - logo_column
    entity_lines = wrapper(12).lines(entity_organ_and_unity, width: entity_width + 1)
    entity_height = text_height(entity_lines.size, 12, :normal, leading: ENTITY_LEADING) +
                    ENTITY_PADDING[0] + ENTITY_PADDING[2]
    logo = logo_image
    logo_height = logo ? logo[:height] + 10 : 10
    body_height = [entity_height, logo_height].max

    { height: TITLE_HEIGHT + body_height, body_height: body_height, entity_lines: entity_lines, logo: logo,
      logo_column: logo_column, entity_width: entity_width }
  end

  # O título ocupa as duas colunas do cabeçalho. Quando ele é mais largo que o brasão e o texto
  # da entidade juntos, o prawn-table reparte a largura do título igualmente entre as colunas, e
  # a do brasão passa dos 70pt. A largura sai do próprio prawn-table, com uma célula de texto no
  # lugar da imagem (a largura da célula do brasão é fixa, a imagem não entra na conta).
  def prawn_header_logo_column
    document = Prawn::Document.new(page_size: 'A4', margin: MARGIN)
    title = document.make_cell(content: TITLE, size: 12, font_style: :bold, height: TITLE_HEIGHT,
                               padding: COLUMN_HEADER_PADDING, colspan: 2)
    logo = document.make_cell(content: '', width: LOGO_COLUMN_WIDTH, rowspan: 4)
    entity = document.make_cell(content: entity_organ_and_unity, size: 12, leading: ENTITY_LEADING, rowspan: 4,
                                padding: ENTITY_PADDING)

    document.make_table([[title], [logo, entity]], width: BOUNDS_WIDTH).column_widths.first
  end

  def draw_header_table
    table = @header_table
    title = full_width_title(TITLE)
    @cursor = 0
    draw_row(title)

    top = TITLE_HEIGHT
    add_rect(x: 0, y: top, width: table[:logo_column], height: table[:body_height])
    add_rect(x: table[:logo_column], y: top, width: table[:entity_width], height: table[:body_height])
    draw_logo(table, top) if table[:logo]
    draw_entity_text(table, top)
  end

  # A imagem é centralizada na área de conteúdo da célula, que o prawn-table desenha 1pt maior
  # que a largura e a altura úteis.
  def draw_logo(table, top)
    logo = table[:logo]
    @page[:images] << {
      x: page_x(5 + ((table[:logo_column] - 10 + 1 - logo[:width]) / 2.0)),
      y: page_y(top + 5 + ((table[:body_height] - 10 + 1 - logo[:height]) / 2.0)),
      width: logo[:width], height: logo[:height]
    }
  end

  # Centralização vertical do Text::Box do Prawn: desce metade da sobra, descontado o
  # descendente, dentro de uma caixa 1pt mais alta que a área de conteúdo.
  def draw_entity_text(table, top)
    lines = table[:entity_lines]
    box_height = table[:body_height] - ENTITY_PADDING[0] - ENTITY_PADDING[2] + 1
    text_block = ASCENDER * 12 + ((lines.size - 1) * (line_height(12) + ENTITY_LEADING)) + (DESCENDER * 12)
    center_shift = (box_height - text_block + (DESCENDER * 12)) * 0.5
    baseline = top + ENTITY_PADDING[0] + cell_text_offset(12) + center_shift

    add_text(x: table[:logo_column], baseline: baseline, width: table[:entity_width] + 1, lines: lines,
             size: 12, align: :center, leading: ENTITY_LEADING)
  end

  def full_width_title(text)
    cell = text_cell(text, width: BOUNDS_WIDTH, size: 12, style: :bold, padding: COLUMN_HEADER_PADDING,
                           align: :center)
    { height: TITLE_HEIGHT, background: ZEBRA_COLOR, cells: [cell.merge(x: 0)] }
  end

  # A tabela de identificação é curta; larguras e alturas saem do próprio prawn-table, que
  # distribui a largura entre as duas colunas conforme o texto de cada célula.
  def identification_table
    values = identification_values
    layout = prawn_identification_layout(values)
    left, right = layout[:column_widths]
    heights = layout[:row_heights]

    header = ->(text, width, x) { cell_at(text, x, width, 8, :bold, COLUMN_HEADER_PADDING, 'LRT') }
    value = ->(text, width, x) { cell_at(text, x, width, 10, :normal, VALUE_PADDING, 'LRB') }

    rows = [
      [header.call('Unidade', left + right, 0)],
      [value.call(values[:unity], left + right, 0)],
      [header.call('Disciplina', left, 0), header.call('Turma', right, left)],
      [value.call(values[:discipline], left, 0), value.call(values[:classroom], right, left)],
      [header.call('Professor', left, 0), header.call('Período', right, left)],
      [value.call(values[:teacher], left, 0), value.call(values[:period], right, left)]
    ].each_with_index.map { |cells, index| { height: heights[index + 1], cells: cells } }

    { rows: [full_width_title('Identificação')] + rows }
  end

  def prawn_identification_layout(values)
    document = Prawn::Document.new(page_size: 'A4', margin: MARGIN)
    header = ->(text, colspan = 1) {
      document.make_cell(content: text, size: 8, font_style: :bold,
                         padding: COLUMN_HEADER_PADDING, colspan: colspan)
    }
    value = ->(text, options = {}) {
      document.make_cell({ content: text, size: 10, padding: VALUE_PADDING }.merge(options))
    }
    title = document.make_cell(content: 'Identificação', size: 12, font_style: :bold, height: TITLE_HEIGHT,
                               padding: COLUMN_HEADER_PADDING, colspan: 2)

    table = document.make_table(
      [
        [title],
        [header.call('Unidade', 2)],
        [value.call(values[:unity], width: 240, colspan: 2)],
        [header.call('Disciplina'), header.call('Turma')],
        [value.call(values[:discipline]), value.call(values[:classroom])],
        [header.call('Professor'), header.call('Período')],
        [value.call(values[:teacher]), value.call(values[:period])]
      ],
      width: BOUNDS_WIDTH
    )

    { column_widths: table.column_widths, row_heights: table.row_heights }
  end

  def general_columns
    widths = column_widths(general_column_cells)
    widths.map { |width| { width: width } }.tap do |columns|
      columns.each_with_index { |column, index| column[:x] = widths.first(index).sum }
    end
  end

  def general_head_row(columns)
    labels = ['Data', contents_label]
    labels << 'Registro das atividades' if @show_daily_activities
    cells = labels.each_with_index.map do |label, index|
      cell_at(label, columns[index][:x], columns[index][:width], 8, :bold, COLUMN_HEADER_PADDING, 'LRT')
    end

    { height: row_height(cells), cells: cells }
  end

  def general_row(record, columns)
    texts = general_texts(record)
    cells = texts.each_with_index.map do |text, index|
      cell_at(text, columns[index][:x], columns[index][:width], 10, :normal, CONTENT_PADDING, 'LRTB')
    end

    { height: row_height(cells), cells: cells }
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

  # Células da tabela de informações gerais, na forma que o cálculo de larguras usa: a coluna da
  # data tem largura fixa, as demais dividem o resto conforme o texto.
  def general_column_cells
    head = [['Data', 8, :bold, COLUMN_HEADER_PADDING], [contents_label, 8, :bold, COLUMN_HEADER_PADDING]]
    head << ['Registro das atividades', 8, :bold, COLUMN_HEADER_PADDING] if @show_daily_activities
    rows = @records.map do |record|
      general_texts(record).map { |text| [text, 10, :normal, CONTENT_PADDING] }
    end

    [head] + rows
  end

  # Larguras de coluna do prawn-table para uma tabela sem células mescladas e com a largura da
  # área: cada coluna tem largura natural (texto numa linha só, limitado à largura da área),
  # mínima (um caractere) e máxima; a sobra ou a falta é repartida na proporção dessas faixas.
  def column_widths(rows)
    columns = rows.transpose.each_with_index.map do |cells, index|
      index.zero? ? fixed_column(DATE_COLUMN_WIDTH) : text_column(cells)
    end

    natural = columns.sum { |column| column[:natural] }
    if BOUNDS_WIDTH - natural < -FLOAT_PRECISION
      shrink_columns(columns, natural)
    elsif BOUNDS_WIDTH - natural > FLOAT_PRECISION
      expand_columns(columns, natural)
    else
      columns.map { |column| column[:natural] }
    end
  end

  def fixed_column(width)
    { natural: width, min: width, max: width }
  end

  def text_column(cells)
    measures = cells.map do |text, size, style, padding|
      horizontal = padding[1] + padding[3]
      content = [wrapper(size, style).single_line_width(text), BOUNDS_WIDTH].min
      { natural: content + horizontal, min: horizontal + [content, wrapper(size, style).single_line_width('M')].min }
    end

    { natural: measures.map { |m| m[:natural] }.max, min: measures.map { |m| m[:min] }.max, max: BOUNDS_WIDTH }
  end

  def shrink_columns(columns, natural)
    minimum = columns.sum { |column| column[:min] }
    factor = (BOUNDS_WIDTH - minimum).to_f / (natural - minimum)
    columns.map { |column| (factor * (column[:natural] - column[:min])) + column[:min] }
  end

  def expand_columns(columns, natural)
    maximum = columns.sum { |column| column[:max] }
    factor = (BOUNDS_WIDTH - natural).to_f / (maximum - natural)
    columns.map { |column| (factor * (column[:max] - column[:natural])) + column[:natural] }
  end

  # --- células -------------------------------------------------------------------------------

  def cell_at(text, x, width, size, style, padding, borders)
    text_cell(text, width: width, size: size, style: style, padding: padding).merge(x: x, borders: borders)
  end

  # Célula de texto do prawn-table: quebra na largura útil mais 1pt de tolerância e altura natural
  # limitada à altura da área.
  def text_cell(text, width:, size:, style: :normal, padding:, align: :left)
    lines = wrapper(size, style).lines(text, width: width - padding[1] - padding[3] + 1)

    { width: width, size: size, style: style, padding: padding, align: align, lines: lines,
      height: text_height(lines.size, size, style) + padding[0] + padding[2] }
  end

  def row_height(cells)
    cells.map { |cell| cell[:height] }.max
  end

  def draw_row(row, background: row[:background])
    elements = []
    row[:cells].each do |cell|
      elements << add_rect(x: cell[:x], y: @cursor, width: cell[:width], height: row[:height],
                           background: background, borders: cell[:borders] || 'LRTB')
      elements << draw_cell_text(cell, row[:height])
    end
    elements.compact
  end

  # Só saem as linhas que cabem na caixa de texto da célula, com a altura da linha menos o
  # padding e 1pt de tolerância.
  def draw_cell_text(cell, row_height)
    padding = cell[:padding]
    box_height = row_height - padding[0] - padding[2] + 1
    lines = cell[:lines].first(max_lines(box_height, cell[:size], cell[:style]))
    return if lines.empty?

    add_text(x: cell[:x] + padding[3], baseline: @cursor + padding[0] + cell_text_offset(cell[:size]),
             width: cell[:width] - padding[1] - padding[3] + 1, lines: lines, size: cell[:size],
             style: cell[:style], align: cell[:align])
  end

  # --- elementos posicionados ----------------------------------------------------------------

  def add_rect(x:, y:, width:, height:, background: nil, borders: 'LRTB')
    rect = { x: page_x(x), y: page_y(y), width: width, height: height, background: background, borders: borders }
    @page[:rects] << rect
    rect
  end

  # O texto é posicionado pela linha de base do Prawn; a view desenha caixas de linha, então o
  # topo da primeira caixa é a linha de base menos a distância até ela na fonte embutida.
  def add_text(x:, baseline:, width:, lines:, size:, style: :normal, align: :left, leading: 0, page: @page)
    css_line_height = line_height(size, style) + leading
    baseline_in_box = ((css_line_height - ((EMBEDDED_ASCENT + EMBEDDED_DESCENT) * size)) / 2) +
                      (EMBEDDED_ASCENT * size)
    lines = lines.map { |line| wrapper(size, style).spaced_chunks(drawable(line)) }
    text = {
      x: page_x(x), y: page_y(baseline - baseline_in_box), width: width, lines: lines,
      size: size,
      bold: style == :bold, align: align, line_height: css_line_height
    }
    page[:texts] << text
    text
  end

  # Tabulação, retorno de carro e demais caracteres de controle não têm largura na Helvetica do
  # Prawn e não aparecem no PDF; no HTML eles abririam espaço.
  def drawable(line)
    line.gsub(/[\u0000-\u001F]/, '')
  end

  def page_x(x)
    MARGIN + x
  end

  def page_y(y)
    MARGIN + y
  end

  # --- medidas -------------------------------------------------------------------------------

  def wrapper(size, style = :normal)
    @wrappers[[size, style]] ||= PrawnTextWrapper.new(size: size, style: style)
  end

  def line_height(size, style = :normal)
    PrawnTextWrapper.line_height(size, style)
  end

  def text_height(lines, size, style, leading: 0)
    return 0 if lines.zero?

    (lines * line_height(size, style)) + ((lines - 1) * leading)
  end

  # Linhas que cabem numa caixa de texto do Prawn com a altura informada.
  def max_lines(height, size, style)
    gap = LINE_GAP.fetch(style) * size
    ((height + TEXT_BOX_TOLERANCE + gap) / line_height(size, style)).floor
  end

  # A célula de tabela do Prawn desce metade da entrelinha e do descendente antes do texto,
  # medidos na fonte regular do documento no corpo padrão, não no corpo da célula.
  def cell_text_offset(size)
    (((LINE_GAP[:normal] + DESCENDER) * DOCUMENT_FONT_SIZE) / 2) + (ASCENDER * size)
  end

  # --- textos --------------------------------------------------------------------------------

  def entity_organ_and_unity
    entity_name = @entity_configuration ? @entity_configuration.entity_name : ''
    organ_name = @entity_configuration ? @entity_configuration.organ_name : ''

    "#{entity_name}\n#{organ_name}\n#{@first_record.content_record.classroom.unity.name}"
  end

  def identification_values
    content_record = @first_record.content_record

    {
      unity: content_record.classroom.unity.name,
      discipline: @first_record.discipline.to_s,
      classroom: content_record.classroom.description,
      teacher: @teacher.name,
      period: @date_start == '' || @date_end == '' ? '-' : "#{@date_start} a #{@date_end}"
    }
  end

  def contents_label
    @contents_label ||= Translator.t('activerecord.attributes.discipline_content_record.contents')
  end

  # O brasão só aparece quando o Prawn conseguiria ler a imagem; formato que ele não lê deixa a
  # célula vazia. A imagem é reduzida para caber em 50x50pt, mantendo a proporção.
  def logo_image
    data = @entity_configuration&.cached_logo_data
    return unless data

    info = Prawn.image_handler.find(data[:data]).new(data[:data])
    width, height = info.calc_image_dimensions(fit: [LOGO_FIT, LOGO_FIT])

    { width: width, height: height, src: @entity_configuration.logo_base64_data_uri }
  rescue Prawn::Errors::UnsupportedImageType
    nil
  rescue StandardError => e
    # O leitor de imagem do Prawn não tem exceção própria para arquivo truncado ou corrompido: ele
    # falha com o erro do ponto em que o arquivo acabou (NoMethodError, ArgumentError). O brasão
    # ilegível não impede o relatório, e o arquivo precisa ser trocado.
    Honeybadger.notify(e, context: { entity_configuration_id: @entity_configuration.id })
    nil
  end
end
