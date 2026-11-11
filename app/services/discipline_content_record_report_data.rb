# Monta o relatório Registros de conteúdos por disciplina já paginado e posicionado, para a view
# só desenhar. O relatório impresso é uma tabela do Prawn que flui pelas páginas; aqui a mesma
# paginação é refeita com as regras do prawn-table (altura de linha, quebra de página, cabeçalho
# repetido, zebra), e cada elemento sai com a posição em pontos a partir do canto superior
# esquerdo da folha.
class DisciplineContentRecordReportData
  PAGE_WIDTH = ReportPixelGrid::PAGE_WIDTH
  PAGE_HEIGHT = ReportPixelGrid::PAGE_HEIGHT
  MARGIN = 5 / 25.4 * 72
  BOUNDS_WIDTH = PAGE_WIDTH - (2 * MARGIN)
  BOUNDS_HEIGHT = PAGE_HEIGHT - (2 * MARGIN)
  GAP = 8
  FOOTER_SPACE = 10
  MIN_SPLIT_LINES = 2
  SIGNATURE_GAP = 30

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

  ASCENDER = PrawnCellLayout::ASCENDER
  DESCENDER = PrawnCellLayout::DESCENDER

  # Folga que o Prawn usa ao comparar alturas.
  FLOAT_PRECISION = 1.0e-9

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
    @layout = PrawnCellLayout.new(margin: MARGIN)
  end

  def call
    load_records
    build_pages

    {
      pages: @layout.pages.each_with_index.map { |page, index| finish_page(page, index) },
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
    new_page(first: true)

    identification
    @cursor += GAP
    general_information
    signatures
  end

  # Com o cabeçalho em todas as páginas, o conteúdo fica numa caixa abaixo dele que termina 10pt
  # acima da margem inferior; sem, o conteúdo usa a página inteira a partir da segunda.
  def new_page(first: false)
    @layout.new_page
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

  def finish_page(page, index)
    @layout.add_text(page: page, x: 0, baseline: BOUNDS_HEIGHT, width: BOUNDS_WIDTH, size: 8,
                     lines: ["Data e hora: #{Time.zone.now.strftime('%d/%m/%Y %H:%M')}"])
    @layout.add_text(page: page, x: BOUNDS_WIDTH - 150, baseline: BOUNDS_HEIGHT - 6 + (ASCENDER * 8), width: 150,
                     size: 8, align: :right, lines: ["Página #{index + 1} de #{@layout.pages.size}"])
    backgrounds = page[:rects].select { |rect| rect[:background] }.map { |rect| ReportPixelGrid.snap(rect) }
    page.merge(rects: backgrounds, lines: ReportPixelGrid.lines(page[:rects]))
  end

  # --- tabelas -------------------------------------------------------------------------------

  def header_table
    logo_column = prawn_header_logo_column
    entity_width = BOUNDS_WIDTH - logo_column
    entity_lines = @layout.wrapper(12).lines(entity_organ_and_unity, width: entity_width + 1)
    entity_height = @layout.text_height(entity_lines.size, 12, :normal, leading: ENTITY_LEADING) +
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
    @layout.add_rect(x: 0, y: top, width: table[:logo_column], height: table[:body_height])
    @layout.add_rect(x: table[:logo_column], y: top, width: table[:entity_width], height: table[:body_height])
    draw_logo(table, top) if table[:logo]
    draw_entity_text(table, top)
  end

  # A imagem é centralizada na área de conteúdo da célula, que o prawn-table desenha 1pt maior
  # que a largura e a altura úteis.
  def draw_logo(table, top)
    logo = table[:logo]
    @layout.add_image(
      x: 5 + ((table[:logo_column] - 10 + 1 - logo[:width]) / 2.0),
      y: top + 5 + ((table[:body_height] - 10 + 1 - logo[:height]) / 2.0),
      width: logo[:width], height: logo[:height]
    )
  end

  # Centralização vertical do Text::Box do Prawn: desce metade da sobra, descontado o
  # descendente, dentro de uma caixa 1pt mais alta que a área de conteúdo.
  def draw_entity_text(table, top)
    lines = table[:entity_lines]
    box_height = table[:body_height] - ENTITY_PADDING[0] - ENTITY_PADDING[2] + 1
    text_block = (ASCENDER * 12) + ((lines.size - 1) * (@layout.line_height(12) + ENTITY_LEADING)) +
                 (DESCENDER * 12)
    center_shift = (box_height - text_block + (DESCENDER * 12)) * 0.5
    baseline = top + ENTITY_PADDING[0] + @layout.cell_text_offset(12) + center_shift

    @layout.add_text(x: table[:logo_column], baseline: baseline, width: table[:entity_width] + 1, lines: lines,
                     size: 12, align: :center, leading: ENTITY_LEADING)
  end

  def full_width_title(text)
    cell = @layout.text_cell(text, width: BOUNDS_WIDTH, size: 12, style: :bold, padding: COLUMN_HEADER_PADDING,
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

    header = lambda do |text, width, x|
      @layout.positioned_cell(text, x: x, width: width, size: 8, style: :bold, padding: COLUMN_HEADER_PADDING,
                                    borders: 'LRT')
    end
    value = lambda do |text, width, x|
      @layout.positioned_cell(text, x: x, width: width, size: 10, style: :normal, padding: VALUE_PADDING,
                                    borders: 'LRB')
    end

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
    widths = PrawnTableColumnWidths.call(
      general_column_cells, table_width: BOUNDS_WIDTH, fixed_widths: { 0 => DATE_COLUMN_WIDTH }
    )
    widths.map { |width| { width: width } }.tap do |columns|
      columns.each_with_index { |column, index| column[:x] = widths.first(index).sum }
    end
  end

  def general_head_row(columns)
    labels = ['Data', contents_label]
    labels << 'Registro das atividades' if @show_daily_activities
    cells = labels.each_with_index.map do |label, index|
      @layout.positioned_cell(label, x: columns[index][:x], width: columns[index][:width], size: 8, style: :bold,
                                     padding: COLUMN_HEADER_PADDING, borders: 'LRT')
    end

    { height: @layout.row_height(cells), cells: cells }
  end

  def general_row(record, columns)
    texts = general_texts(record)
    cells = texts.each_with_index.map do |text, index|
      @layout.positioned_cell(text, x: columns[index][:x], width: columns[index][:width], size: 10, style: :normal,
                                    padding: CONTENT_PADDING, borders: 'LRTB')
    end

    { height: @layout.row_height(cells), cells: cells }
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

  def draw_row(row, background: row[:background])
    @layout.draw_row(row, top: @cursor, background: background)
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
