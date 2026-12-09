require 'rails_helper'

RSpec.describe PositionedLayout::CellLayout, type: :service do
  subject(:layout) { described_class.new(margin: 10) }

  let(:padding) { [5, 5, 5, 5] }

  before { layout.new_page }

  describe '#text_cell' do
    it 'wraps the text in the cell width and sums the padding to the text height' do
      cell = layout.text_cell("Leitura\nEscrita", width: 100, size: 10, padding: padding)

      expect(cell[:lines]).to eq(%w[Leitura Escrita])
      expect(cell[:height]).to be_within(1.0e-9).of((2 * PositionedLayout::TextWrapper.line_height(10)) + 10)
    end
  end

  describe '#draw_row' do
    let(:cells) do
      [
        layout.positioned_cell('01/02/2017', x: 0, width: 60, size: 10, style: :normal, padding: padding,
                                             borders: 'LRTB'),
        layout.positioned_cell('Leitura', x: 60, width: 200, size: 10, style: :normal, padding: padding,
                                          borders: 'LRT')
      ]
    end

    it 'draws one rectangle per cell at the row top, moved by the margin' do
      layout.draw_row({ height: 30, cells: cells }, top: 100, background: '#DEDEDE')

      expect(layout.page[:rects]).to eq(
        [
          { x: 10, y: 110, width: 60, height: 30, background: '#DEDEDE', borders: 'LRTB' },
          { x: 70, y: 110, width: 200, height: 30, background: '#DEDEDE', borders: 'LRT' }
        ]
      )
      expect(layout.page[:texts].map { |text| text[:lines].map { |chunks| chunks.map(&:first).join } })
        .to eq([['01/02/2017'], ['Leitura']])
    end

    it 'draws only the lines that fit in the row height' do
      tall = layout.positioned_cell("a\nb\nc\nd", x: 0, width: 60, size: 10, style: :normal, padding: padding,
                                                  borders: 'LRTB')

      layout.draw_row({ height: 10 + (2 * PositionedLayout::TextWrapper.line_height(10)), cells: [tall] }, top: 0)

      expect(layout.page[:texts].first[:lines].map { |chunks| chunks.map(&:first).join }).to eq(%w[a b])
    end

    it 'draws the text of the italic and of the bold italic cells' do
      cells = %i[italic bold_italic].each_with_index.map do |style, index|
        layout.positioned_cell('Leitura', x: index * 100, width: 100, size: 10, style: style, padding: padding,
                                          borders: 'LRTB')
      end

      layout.draw_row({ height: layout.row_height(cells), cells: cells }, top: 0)

      expect(layout.page[:texts].map { |text| [text[:lines].first.map(&:first).join, text[:bold], text[:italic]] })
        .to eq([['Leitura', false, true], ['Leitura', true, true]])
    end
  end

  describe '#add_text' do
    it 'drops the control characters that Prawn does not print' do
      layout.add_text(x: 0, baseline: 20, width: 100, lines: ["a\tb\r"], size: 10)

      expect(layout.page[:texts].first[:lines].first.map(&:first).join).to eq('ab')
    end

    it 'marks the bold and the italic of the style' do
      %i[normal bold italic bold_italic].each do |style|
        layout.add_text(x: 0, baseline: 20, width: 100, lines: ['texto'], size: 10, style: style)
      end

      expect(layout.page[:texts].map { |text| text.values_at(:bold, :italic) })
        .to eq([[false, false], [true, false], [false, true], [true, true]])
    end

    it 'gives the italic the line height of the regular and the bold italic that of the bold' do
      %i[italic bold_italic].each do |style|
        layout.add_text(x: 0, baseline: 20, width: 100, lines: ['texto'], size: 10, style: style)
      end

      expect(layout.page[:texts].map { |text| text[:line_height].round(4) }).to eq([11.56, 11.9])
    end
  end

  describe '#new_page' do
    it 'is required before drawing' do
      unopened = described_class.new(margin: 10)

      expect { unopened.add_rect(x: 0, y: 0, width: 10, height: 10) }
        .to raise_error(described_class::NoPageError)
      expect { unopened.add_text(x: 0, baseline: 20, width: 100, lines: ['a'], size: 10) }
        .to raise_error(described_class::NoPageError)
      expect { unopened.add_image(x: 0, y: 0, width: 10, height: 10) }
        .to raise_error(described_class::NoPageError)
    end

    it 'keeps the pages in the order they are opened' do
      second = layout.new_page

      expect(layout.pages.size).to eq(2)
      expect(layout.page).to be(second)
    end
  end
end
