require 'rails_helper'

RSpec.describe PositionedLayout::PrawnText, type: :service do
  subject(:prawn_text) { described_class.new }

  let(:width) { 556.93 }

  describe '#plain_height' do
    let(:document) { Prawn::Document.new }

    it 'measures like the Prawn height_of, counting tags as text' do
      text = "<p>#{'Texto do plano de aula ' * 60}</p>\n\nfim"

      expect(prawn_text.plain_height(text, width: width, size: 10, limit: 500))
        .to be_within(0.0001).of(document.height_of(text, width: width, size: 10))
    end

    it 'measures an empty text as zero, like the Prawn' do
      expect(prawn_text.plain_height('', width: width, size: 10, limit: 500)).to eq(0)
    end

    it 'returns nil when the text is taller than the limit' do
      text = 'Texto do plano de aula ' * 2000

      expect(document.height_of(text, width: width, size: 10)).to be > 500
      expect(prawn_text.plain_height(text, width: width, size: 10, limit: 500)).to be_nil
    end

    it 'measures the whole text when the first part fits' do
      text = "#{'a' * 30}\n" * 40

      expect(prawn_text.plain_height(text, width: width, size: 10, limit: 600))
        .to be_within(0.0001).of(document.height_of(text, width: width, size: 10))
    end
  end

  describe '#formatted_box' do
    def printed(box)
      box[:fragments].map { |fragment| fragment[:text] }.join
    end

    it 'gives each fragment the style and the position the Prawn draws it at' do
      box = prawn_text.formatted_box('Um <b>dois</b> <i>três</i> <b><i>quatro</i></b> <u>cinco</u>',
                                     width: width, height: 100, size: 10)
      styles = box[:fragments].reject { |fragment| fragment[:text].strip.empty? }
                              .map { |fragment| [fragment[:text].strip, fragment[:style], fragment[:underline]] }

      expect(styles).to eq(
        [['Um', :normal, false], ['dois', :bold, false], ['três', :italic, false], ['quatro', :bold_italic, false],
         ['cinco', :normal, true]]
      )
      expect(box[:fragments].first).to include(x: 0, baseline: be_within(0.0001).of(7.18), size: 10)
    end

    it 'returns what does not fit with its formatting' do
      text = (['Leitura <b>compartilhada</b> do texto'] * 200).join(' e ')
      box = prawn_text.formatted_box(text, width: width, height: 50, size: 10)

      expect(box[:remaining]).to include(hash_including(text: 'compartilhada', styles: [:bold]))
    end

    it 'breaks the lines like a box that receives the whole text' do
      text = (['Leitura <b>compartilhada</b> do texto'] * 2000).join(' e ')
      whole = described_class::CapturingBox.new(
        Prawn::Text::Formatted::Parser.format(text), document: Prawn::Document.new, width: width, height: 300,
                                                     size: 10, at: [0, 0]
      )
      remaining = whole.render(dry_run: true)
      box = prawn_text.formatted_box(text, width: width, height: 300, size: 10)

      expect(box[:fragments].map { |fragment| fragment.values_at(:text, :x, :baseline) })
        .to eq(whole.fragments.map { |fragment| fragment.values_at(:text, :x, :baseline) })
      expect(box[:remaining].map { |fragment| fragment[:text] }.join)
        .to eq(remaining.map { |fragment| fragment[:text] }.join)
    end

    it 'prints the text of the tags the parser does not understand, as the Prawn does' do
      box = prawn_text.formatted_box('<div>bloco</div>', width: width, height: 100, size: 10)

      expect(printed(box)).to eq('div>bloco/div>')
    end
  end
end
