require 'rails_helper'

RSpec.describe PositionedLayout::ColumnWidths, type: :service do
  let(:padding) { [5, 5, 5, 5] }

  def prawn_widths(rows, table_width, fixed_widths)
    # A célula de texto tem como máxima a área do documento; nos relatórios ela é a largura da tabela.
    document = Prawn::Document.new(page_size: [table_width, 800], margin: 0)
    data = rows.map do |cells|
      cells.each_with_index.map do |(text, size, style, cell_padding, cell_width), index|
        options = { content: text, size: size, font_style: style, padding: cell_padding }
        options[:width] = fixed_widths[index] if fixed_widths.key?(index)
        options[:width] = cell_width if cell_width
        document.make_cell(options)
      end
    end

    document.make_table(data, width: table_width).column_widths
  end

  shared_examples 'the prawn-table column widths' do
    it 'matches the widths prawn-table gives to the same cells' do
      widths = described_class.call(rows, table_width: 400, fixed_widths: { 0 => 60 })

      expect(widths.sum).to be_within(1.0e-6).of(400)
      widths.zip(prawn_widths(rows, 400, 0 => 60)).each do |width, prawn_width|
        expect(width).to be_within(1.0e-6).of(prawn_width)
      end
    end
  end

  context 'when the texts are shorter than the table' do
    let(:rows) do
      [
        [['Data', 8, :bold, padding], ['Conteúdos', 8, :bold, padding]],
        [['01/02/2017', 10, :normal, padding], ['Leitura', 10, :normal, padding]]
      ]
    end

    include_examples 'the prawn-table column widths'
  end

  context 'when the texts are longer than the table' do
    let(:rows) do
      [
        [['Data', 8, :bold, padding], ['Conteúdos', 8, :bold, padding], ['Atividades', 8, :bold, padding]],
        [['01/02/2017', 10, :normal, padding], ['Leitura ' * 40, 10, :normal, padding],
         ['Roda de conversa e produção de texto ' * 20, 10, :normal, padding]]
      ]
    end

    include_examples 'the prawn-table column widths'
  end

  # O Prawn fixa a largura só na célula do cabeçalho: as linhas não a definem, e a coluna se alarga
  # quando o texto das outras não ocupa a tabela, ou fica perto da largura fixa quando ocupa.
  context 'when only the header cell of a column has a fixed width' do
    def header_fixed(texts)
      [
        [['Data inicial', 8, :bold, padding, 60], ['Data final', 8, :bold, padding, 60],
         ['Conteúdos', 8, :bold, padding]],
        texts.map { |text| [text, 10, :normal, padding] }
      ]
    end

    it 'widens the column like prawn-table when the other texts are short' do
      rows = header_fixed(%w[01/02/2017 07/02/2017 Leitura])
      widths = described_class.call(rows, table_width: 400)

      expect(widths.first).to be > 100
      widths.zip(prawn_widths(rows, 400, {})).each do |width, prawn_width|
        expect(width).to be_within(1.0e-6).of(prawn_width)
      end
    end

    it 'keeps the column close to the fixed width like prawn-table when the other texts fill the table' do
      rows = header_fixed(['01/02/2017', '07/02/2017', 'Leitura e escrita ' * 40])
      widths = described_class.call(rows, table_width: 400)

      expect(widths.first).to be_within(1).of(60)
      widths.zip(prawn_widths(rows, 400, {})).each do |width, prawn_width|
        expect(width).to be_within(1.0e-6).of(prawn_width)
      end
    end
  end
end
