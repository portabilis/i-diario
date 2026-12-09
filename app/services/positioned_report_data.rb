# Base dos relatórios convertidos do Prawn que herdam o cabeçalho do BaseReport: monta o relatório já
# paginado e posicionado, para a view só desenhar, com cada elemento na posição em pontos a partir do
# canto superior esquerdo da folha. Cuida do que o BaseReport desenha igual em todos eles: o
# cabeçalho (título, brasão, entidade, órgão e unidade), repetido em todas as páginas ou só na
# primeira conforme a configuração geral, a tabela de identificação por blocos, a área em que o
# conteúdo flui e o rodapé com a data de emissão e o número da página.
#
# A subclasse informa o título, a unidade do cabeçalho e os blocos da identificação, e monta o
# conteúdo em `build_pages`, começando por `new_page(first: true)`.
class PositionedReportData
  PAGE_WIDTH = PositionedLayout::PixelGrid::PAGE_WIDTH
  PAGE_HEIGHT = PositionedLayout::PixelGrid::PAGE_HEIGHT
  MARGIN = 5 / 25.4 * 72
  BOUNDS_WIDTH = PAGE_WIDTH - (2 * MARGIN)
  BOUNDS_HEIGHT = PAGE_HEIGHT - (2 * MARGIN)
  GAP = 8
  FOOTER_SPACE = 10

  ZEBRA_COLOR = '#DEDEDE'.freeze
  COLUMN_HEADER_PADDING = [2, 2, 4, 4].freeze
  VALUE_PADDING = [0, 2, 4, 4].freeze
  TITLE_HEIGHT = 20
  LOGO_FIT = 50
  LOGO_COLUMN_WIDTH = 70
  ENTITY_PADDING = [6, 0, 8, 0].freeze
  ENTITY_LEADING = 1.5

  ASCENDER = PositionedLayout::CellLayout::ASCENDER
  DESCENDER = PositionedLayout::CellLayout::DESCENDER

  # Folga que o Prawn usa ao comparar alturas.
  FLOAT_PRECISION = 1.0e-9

  def self.call(**args)
    new(**args).call
  end

  def initialize(entity_configuration:)
    @entity_configuration = entity_configuration
    @header_on_all_pages = GeneralConfiguration.current.display_header_on_all_reports_pages
    @layout = PositionedLayout::CellLayout.new(margin: MARGIN)
  end

  def call
    build_pages

    {
      pages: @layout.pages.each_with_index.map { |page, index| finish_page(page, index) },
      logo_src: @header_table[:logo] && @header_table[:logo][:src]
    }
  end

  private

  # --- definidos pela subclasse ----------------------------------------------------------------

  # Título do relatório, na faixa do cabeçalho.
  def title
    raise NotImplementedError
  end

  # Unidade escolar, na última linha do texto ao lado do brasão.
  def header_unity_name
    raise NotImplementedError
  end

  # Blocos da tabela de identificação: uma lista de linhas, cada uma com as células que ficam lado
  # a lado, { label:, value:, colspan:, width: }. O rótulo vai no cabeçalho de 8pt e o valor numa
  # linha de 10pt abaixo dele; colspan (1 quando omitido) e largura fixa (livre quando omitida)
  # são os do prawn-table.
  def identification_blocks
    raise NotImplementedError
  end

  # Monta as páginas, começando por `new_page(first: true)`.
  def build_pages
    raise NotImplementedError
  end

  # --- paginação ---------------------------------------------------------------------------

  # Com o cabeçalho em todas as páginas, o conteúdo fica numa caixa abaixo dele que termina 10pt
  # acima da margem inferior; sem, o conteúdo usa a página inteira a partir da segunda.
  def new_page(first: false)
    @header_table ||= header_table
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

  def finish_page(page, index)
    @layout.add_text(page: page, x: 0, baseline: BOUNDS_HEIGHT, width: BOUNDS_WIDTH, size: 8,
                     lines: ["Data e hora: #{Time.zone.now.strftime('%d/%m/%Y %H:%M')}"])
    @layout.add_text(page: page, x: BOUNDS_WIDTH - 150, baseline: BOUNDS_HEIGHT - 6 + (ASCENDER * 8), width: 150,
                     size: 8, align: :right, lines: ["Página #{index + 1} de #{@layout.pages.size}"])
    backgrounds = page[:rects].select { |rect| rect[:background] }.map { |rect| PositionedLayout::PixelGrid.snap(rect) }
    page.merge(rects: backgrounds, lines: PositionedLayout::PixelGrid.lines(page[:rects]))
  end

  # --- tabelas -------------------------------------------------------------------------------

  def header_table
    logo_column = prawn_header_logo_column
    entity_width = BOUNDS_WIDTH - logo_column
    entity_lines = @layout.wrapper(12).lines(entity_organ_and_unity, width: entity_width + 1)
    entity_height = @layout.text_height(entity_lines.size, 12, :normal, leading: ENTITY_LEADING) +
                    ENTITY_PADDING[0] + ENTITY_PADDING[2]
    logo = PositionedLayout::LogoImage.call(@entity_configuration, fit: [LOGO_FIT, LOGO_FIT])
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
    title = document.make_cell(content: self.title, size: 12, font_style: :bold, height: TITLE_HEIGHT,
                               padding: COLUMN_HEADER_PADDING, colspan: 2)
    logo = document.make_cell(content: '', width: LOGO_COLUMN_WIDTH, rowspan: 4)
    entity = document.make_cell(content: entity_organ_and_unity, size: 12, leading: ENTITY_LEADING, rowspan: 4,
                                padding: ENTITY_PADDING)

    document.make_table([[title], [logo, entity]], width: BOUNDS_WIDTH).column_widths.first
  end

  def draw_header_table
    table = @header_table
    title = full_width_title(self.title)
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
  # distribui a largura entre as colunas conforme o texto de cada célula.
  def identification_table
    blocks = identification_blocks
    layout = prawn_identification_layout(blocks)

    rows = blocks.each_with_index.flat_map do |block, index|
      cells = identification_cells(block, layout[:column_widths])
      [
        identification_row(layout[:row_heights][2 * index], cells, :label),
        identification_row(layout[:row_heights][(2 * index) + 1], cells, :value)
      ]
    end

    { rows: [full_width_title('Identificação')] + rows }
  end

  # Cada célula com a posição e a largura que a coluna (ou colunas, com colspan) lhe dá.
  def identification_cells(block, column_widths)
    column = 0

    block.map do |cell|
      span = cell[:colspan] || 1
      positioned = cell.merge(x: column_widths.first(column).sum, total_width: column_widths[column, span].sum)
      column += span
      positioned
    end
  end

  def identification_row(height, cells, part)
    positioned = cells.map do |cell|
      if part == :label
        @layout.positioned_cell(cell[:label], x: cell[:x], width: cell[:total_width], size: 8, style: :bold,
                                              padding: COLUMN_HEADER_PADDING, borders: 'LRT')
      else
        @layout.positioned_cell(cell[:value], x: cell[:x], width: cell[:total_width], size: 10, style: :normal,
                                              padding: VALUE_PADDING, borders: 'LRB')
      end
    end

    { height: height, cells: positioned }
  end

  # A faixa "Identificação" está na mesma tabela no relatório impresso, ocupando todas as colunas:
  # quando o texto das células não cabe na largura, ela entra na conta e as colunas somam a largura
  # da tabela. Sem a faixa, o prawn-table devolve colunas que passam da borda.
  def prawn_identification_layout(blocks)
    document = Prawn::Document.new(page_size: 'A4', margin: MARGIN)
    columns = blocks.map { |block| block.sum { |cell| cell[:colspan] || 1 } }.max
    title = document.make_cell(content: 'Identificação', size: 12, font_style: :bold, height: TITLE_HEIGHT,
                               padding: COLUMN_HEADER_PADDING, colspan: columns)
    rows = blocks.flat_map do |block|
      [
        block.map do |cell|
          document.make_cell(content: cell[:label], size: 8, font_style: :bold, padding: COLUMN_HEADER_PADDING,
                             colspan: cell[:colspan] || 1)
        end,
        block.map do |cell|
          document.make_cell({ content: cell[:value], size: 10, padding: VALUE_PADDING, colspan: cell[:colspan] || 1,
                               width: cell[:width] }.compact)
        end
      ]
    end

    table = document.make_table([[title]] + rows, width: BOUNDS_WIDTH)

    { column_widths: table.column_widths, row_heights: table.row_heights.drop(1) }
  end

  def draw_row(row, background: row[:background])
    @layout.draw_row(row, top: @cursor, background: background)
  end

  # --- textos --------------------------------------------------------------------------------

  def entity_organ_and_unity
    entity_name = @entity_configuration ? @entity_configuration.entity_name : ''
    organ_name = @entity_configuration ? @entity_configuration.organ_name : ''

    "#{entity_name}\n#{organ_name}\n#{header_unity_name}"
  end
end
