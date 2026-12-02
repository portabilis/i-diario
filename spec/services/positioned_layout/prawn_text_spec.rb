require 'rails_helper'

RSpec.describe PositionedLayout::PrawnText, type: :service do
  subject(:prawn_text) { described_class.new }

  let(:width) { 556.93 }

  describe '.inline_markup' do
    it 'keeps the tags the Prawn parser understands' do
      expect(described_class.inline_markup('<p>Texto <b>forte</b>, <i>leve</i> e <u>marcado</u></p><br>'))
        .to eq('<p>Texto <b>forte</b>, <i>leve</i> e <u>marcado</u></p><br>')
    end

    it 'turns block elements into paragraphs and drops the other html tags' do
      expect(described_class.inline_markup('<div>Um</div><span style="color: red">dois</span><hr>três'))
        .to eq('<p>Um</p>dois<br>três')
    end

    it 'drops the attributes of the tags the parser understands without them' do
      expect(described_class.inline_markup('<p style="text-align: center;">Centro</p>')).to eq('<p>Centro</p>')
    end

    it 'decodes the html entities and keeps the escaped characters escaped for the parser' do
      expect(described_class.inline_markup('a&nbsp;b &quot;c&quot; &amp; &lt;d&gt;')).to eq('a b "c" &amp; &lt;d&gt;')
    end

    it 'keeps text between angle brackets that is not an html tag' do
      expect(described_class.inline_markup('Ver <https://exemplo.com.br/a?b=1>'))
        .to eq('Ver &lt;https://exemplo.com.br/a?b=1&gt;')
    end

    it 'drops scripts and styles with their content' do
      expect(described_class.inline_markup('a<script>alert(1)</script>b<style>p {}</style>c')).to eq('abc')
    end

    it 'replaces characters the embedded font does not have' do
      expect(described_class.inline_markup("ok \u{1F600}")).to eq('ok ?')
    end
  end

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

    it 'measures the text whose height is the limit, like the Prawn compares with the space left' do
      text = 'Texto do plano de aula ' * 100
      height = document.height_of(text, width: width, size: 10)

      expect(prawn_text.plain_height(text, width: width, size: 10, limit: height)).to be_within(0.0001).of(height)
      expect(prawn_text.plain_height(text, width: width, size: 10, limit: height - 0.01)).to be_nil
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

    it 'keeps the address of the link of each fragment' do
      box = prawn_text.formatted_box('Ver <a href="https://exemplo.com.br">o vídeo</a>', width: width, height: 100,
                                                                                         size: 10)

      expect(box[:fragments].map { |fragment| [fragment[:text], fragment[:link]] })
        .to eq([['Ver ', nil], ['o vídeo', 'https://exemplo.com.br']])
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

    it 'returns the whole text as remaining when the box has no height' do
      text = "<font size='8'><b>Parecer</b></font>\nTexto do parecer"
      box = Timeout.timeout(10) { prawn_text.formatted_box(text, width: width, height: 0, size: 10) }

      expect(box[:fragments]).to be_empty
      expect(box[:remaining].map { |fragment| fragment[:text] }.join).to eq("Parecer\nTexto do parecer")
    end

    it 'prints the text of the tags the parser does not understand, as the Prawn does' do
      box = prawn_text.formatted_box('<div>bloco</div>', width: width, height: 100, size: 10)

      expect(printed(box)).to eq('div>bloco/div>')
    end
  end
end
