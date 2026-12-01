module PositionedLayout
  # Desenha linhas de tabela como a célula de tabela do Prawn, em elementos posicionados em pontos a
  # partir do canto superior esquerdo da folha: retângulos de célula e blocos de linhas de texto já
  # quebradas, que a view só desenha. Guarda as páginas na ordem em que são abertas; quem usa decide
  # quando abrir página e em que altura cada linha começa, medida a partir da margem superior.
  class CellLayout
    # Desenhar exige uma página aberta: a primeira só existe depois de new_page.
    class NoPageError < StandardError; end

    # Proporções da Helvetica (AFM) usadas pelo Prawn. Nesta versão do Prawn o descendente é
    # positivo: a altura da linha é ascendente + descendente + entrelinha. O itálico tem a
    # entrelinha da regular, e o negrito-itálico a do negrito.
    ASCENDER = 0.718
    DESCENDER = 0.207
    LINE_GAP = { normal: 0.231, bold: 0.265, italic: 0.231, bold_italic: 0.265 }.freeze

    # Proporções da fonte que o motor de PDF embute no lugar da Helvetica (Liberation Sans, mesma
    # largura de caracteres). Servem para converter a linha de base do Prawn no topo da caixa de
    # linha do CSS.
    EMBEDDED_ASCENT = 0.905
    EMBEDDED_DESCENT = 0.212

    # Corpo da fonte do documento Prawn quando nenhum é definido.
    DOCUMENT_FONT_SIZE = 12

    # Folga que o Prawn usa ao comparar a altura do texto com a da caixa.
    TEXT_BOX_TOLERANCE = 1.0e-4

    attr_reader :pages, :page

    def initialize(margin:)
      @margin = margin
      @pages = []
      @wrappers = {}
    end

    def new_page
      @page = { rects: [], texts: [], images: [] }
      @pages << @page
      @page
    end

    # --- células -------------------------------------------------------------------------------

    # Célula de texto do prawn-table: quebra na largura útil mais 1pt de tolerância e altura natural
    # limitada à altura da área.
    def text_cell(text, width:, size:, style: :normal, padding:, align: :left)
      lines = wrapper(size, style).lines(text, width: width - padding[1] - padding[3] + 1)

      { width: width, size: size, style: style, padding: padding, align: align, lines: lines,
        height: text_height(lines.size, size, style) + padding[0] + padding[2] }
    end

    # Célula de texto com a posição na linha e as bordas que ela desenha ('T', 'B', 'L', 'R').
    def positioned_cell(text, x:, width:, size:, style:, padding:, borders:)
      text_cell(text, width: width, size: size, style: style, padding: padding).merge(x: x, borders: borders)
    end

    def row_height(cells)
      cells.map { |cell| cell[:height] }.max
    end

    def draw_row(row, top:, background: row[:background])
      row[:cells].each do |cell|
        add_rect(x: cell[:x], y: top, width: cell[:width], height: row[:height],
                 background: background, borders: cell[:borders] || 'LRTB')
        draw_cell_text(cell, top, row[:height])
      end
    end

    # --- elementos posicionados ----------------------------------------------------------------

    def add_rect(x:, y:, width:, height:, background: nil, borders: 'LRTB')
      rect = { x: page_x(x), y: page_y(y), width: width, height: height, background: background, borders: borders }
      current_page[:rects] << rect
      rect
    end

    # O texto é posicionado pela linha de base do Prawn; a view desenha caixas de linha, então o
    # topo da primeira caixa é a linha de base menos a distância até ela na fonte embutida.
    def add_text(x:, baseline:, width:, lines:, size:, style: :normal, align: :left, leading: 0, page: current_page)
      css_line_height = line_height(size, style) + leading
      baseline_in_box = ((css_line_height - ((EMBEDDED_ASCENT + EMBEDDED_DESCENT) * size)) / 2) +
                        (EMBEDDED_ASCENT * size)
      lines = lines.map { |line| wrapper(size, style).spaced_chunks(drawable(line)) }
      text = {
        x: page_x(x), y: page_y(baseline - baseline_in_box), width: width, lines: lines,
        size: size,
        bold: %i[bold bold_italic].include?(style), italic: %i[italic bold_italic].include?(style), align: align,
        line_height: css_line_height
      }
      page[:texts] << text
      text
    end

    def add_image(x:, y:, width:, height:)
      current_page[:images] << { x: page_x(x), y: page_y(y), width: width, height: height }
    end

    # Tabulação, retorno de carro e demais caracteres de controle não têm largura na Helvetica do
    # Prawn e não aparecem no PDF; no HTML eles abririam espaço.
    def drawable(line)
      line.gsub(/[\u0000-\u001F]/, '')
    end

    # --- medidas -------------------------------------------------------------------------------

    def wrapper(size, style = :normal)
      @wrappers[[size, style]] ||= TextWrapper.new(size: size, style: style)
    end

    def line_height(size, style = :normal)
      TextWrapper.line_height(size, style)
    end

    def text_height(lines, size, style, leading: 0)
      return 0 if lines.zero?

      (lines * line_height(size, style)) + ((lines - 1) * leading)
    end

    # A célula de tabela do Prawn desce metade da entrelinha e do descendente antes do texto,
    # medidos na fonte regular do documento no corpo padrão, não no corpo da célula.
    def cell_text_offset(size)
      (((LINE_GAP[:normal] + DESCENDER) * DOCUMENT_FONT_SIZE) / 2) + (ASCENDER * size)
    end

    private

    # Só saem as linhas que cabem na caixa de texto da célula, com a altura da linha menos o
    # padding e 1pt de tolerância.
    def draw_cell_text(cell, top, row_height)
      padding = cell[:padding]
      box_height = row_height - padding[0] - padding[2] + 1
      lines = cell[:lines].first(max_lines(box_height, cell[:size], cell[:style]))
      return if lines.empty?

      add_text(x: cell[:x] + padding[3], baseline: top + padding[0] + cell_text_offset(cell[:size]),
               width: cell[:width] - padding[1] - padding[3] + 1, lines: lines, size: cell[:size],
               style: cell[:style], align: cell[:align])
    end

    # Linhas que cabem numa caixa de texto do Prawn com a altura informada.
    def max_lines(height, size, style)
      gap = LINE_GAP.fetch(style) * size
      ((height + TEXT_BOX_TOLERANCE + gap) / line_height(size, style)).floor
    end

    def current_page
      @page || raise(NoPageError, 'call new_page before drawing')
    end

    def page_x(x)
      @margin + x
    end

    def page_y(y)
      @margin + y
    end
  end
end
