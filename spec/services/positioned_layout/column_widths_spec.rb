require 'rails_helper'

RSpec.describe PositionedLayout::ColumnWidths, type: :service do
  let(:padding) { [5, 5, 5, 5] }

  def prawn_widths(rows, table_width, fixed_widths)
    document = Prawn::Document.new(page_size: 'A4', margin: 0)
    data = rows.map do |cells|
      cells.each_with_index.map do |(text, size, style, cell_padding), index|
        options = { content: text, size: size, font_style: style, padding: cell_padding }
        options[:width] = fixed_widths[index] if fixed_widths.key?(index)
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
end
