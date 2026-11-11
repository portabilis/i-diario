module PositionedLayout
  # Larguras de coluna do prawn-table para uma tabela sem células mescladas que ocupa a largura
  # informada: cada coluna tem largura natural (texto numa linha só, limitado à largura da tabela),
  # mínima (um caractere) e máxima; a sobra ou a falta é repartida na proporção dessas faixas.
  #
  # Cada célula é [texto, corpo, estilo, padding], com o padding na ordem do Prawn (topo, direita,
  # base, esquerda). Coluna de largura fixa não entra na conta do texto. A célula pode trazer a
  # largura fixa só dela como quinto elemento ([texto, corpo, estilo, padding, largura]), quando o
  # Prawn a define numa célula da coluna e não nas outras: a coluna fica com a maior largura natural
  # e a maior mínima das células, e com a máxima da tabela que as células de texto têm.
  class ColumnWidths
    # Folga que o Prawn usa ao comparar larguras.
    FLOAT_PRECISION = 1.0e-9

    def self.call(rows, table_width:, fixed_widths: {})
      new(table_width: table_width, fixed_widths: fixed_widths).call(rows)
    end

    def initialize(table_width:, fixed_widths:)
      @table_width = table_width
      @fixed_widths = fixed_widths
      @wrappers = {}
    end

    def call(rows)
      columns = rows.transpose.each_with_index.map do |cells, index|
        @fixed_widths.key?(index) ? fixed_column(@fixed_widths[index]) : text_column(cells)
      end

      distribute(columns)
    end

    private

    def distribute(columns)
      natural = columns.sum { |column| column[:natural] }
      if @table_width - natural < -FLOAT_PRECISION
        shrink_columns(columns, natural)
      elsif @table_width - natural > FLOAT_PRECISION
        expand_columns(columns, natural)
      else
        columns.map { |column| column[:natural] }
      end
    end

    def fixed_column(width)
      { natural: width, min: width, max: width }
    end

    def text_column(cells)
      measures = cells.map { |cell| cell_measure(*cell) }

      { natural: measures.map { |m| m[:natural] }.max, min: measures.map { |m| m[:min] }.max,
        max: measures.map { |m| m[:max] }.max }
    end

    def cell_measure(text, size, style, padding, width = nil)
      return fixed_column(width) if width

      horizontal = padding[1] + padding[3]
      content = [wrapper(size, style).single_line_width(text), @table_width].min

      { natural: content + horizontal, min: horizontal + [content, wrapper(size, style).single_line_width('M')].min,
        max: @table_width }
    end

    def shrink_columns(columns, natural)
      minimum = columns.sum { |column| column[:min] }
      factor = (@table_width - minimum).to_f / (natural - minimum)
      columns.map { |column| (factor * (column[:natural] - column[:min])) + column[:min] }
    end

    def expand_columns(columns, natural)
      maximum = columns.sum { |column| column[:max] }
      factor = (@table_width - natural).to_f / (maximum - natural)
      columns.map { |column| (factor * (column[:max] - column[:natural])) + column[:natural] }
    end

    def wrapper(size, style)
      @wrappers[[size, style]] ||= TextWrapper.new(size: size, style: style)
    end
  end
end
