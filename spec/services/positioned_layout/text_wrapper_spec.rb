require 'rails_helper'

RSpec.describe PositionedLayout::TextWrapper, type: :service do
  subject(:wrapper) { described_class.new(size: 10) }

  # Linhas que o próprio Prawn imprime para o mesmo texto e a mesma largura.
  def prawn_lines(text, width:, size: 10, style: :normal)
    document = Prawn::Document.new
    document.font('Helvetica', style: style)
    box = Prawn::Text::Box.new(text, size: size, width: width, height: 1e7, document: document)
    box.render(dry_run: true)
    box.instance_variable_get(:@printed_lines).map do |line|
      line.dup.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8).rstrip
    end
  end

  describe '#lines' do
    texts = [
      'Leitura e interpretação de textos narrativos, com ênfase em contos, crônicas e fábulas ' \
        'da literatura brasileira, identificando elementos da narrativa e o ponto de vista do narrador.',
      "Primeiro parágrafo curto\r\nSegundo parágrafo, depois de uma quebra com retorno de carro\r\n\r\nFim",
      "Texto\tcom\ttabulações  e   espaços    repetidos entre as palavras que se estendem pela linha",
      'Palavras-compostas-com-hífen quebram-depois-do-hífen quando-não-cabem na-linha-inteira',
      'Umapalavramuitolongasemnenhumespaçoquenãocabenalinhaequebraporcaractere',
      "Hífen­condicional no meio de pa­la­vras longas que precisam quebrar",
      'LÍNGUA PORTUGUESA – 8º ANO CAMPOS DE ATUAÇÃO PRÁTICAS DE LINGUAGEM AVALIAÇÃO'
    ]

    texts.each_with_index do |text, index|
      [61, 150.25, 251, 497.93].each do |width|
        it "breaks text #{index} at width #{width} exactly as Prawn" do
          expect(wrapper.lines(text, width: width).map(&:rstrip)).to eq(prawn_lines(text, width: width))
        end
      end
    end

    it 'breaks bold text exactly as Prawn' do
      text = 'Registro das atividades'
      bold = described_class.new(size: 8, style: :bold)

      expect(bold.lines(text, width: 60)).to eq(prawn_lines(text, width: 60, size: 8, style: :bold))
    end

    it 'returns no line for an empty text' do
      expect(wrapper.lines('', width: 100)).to eq([])
    end

    it 'returns one empty line for a text with only spaces' do
      expect(wrapper.lines('   ', width: 100)).to eq([''])
    end

    it 'keeps empty lines between paragraphs and drops the last line break' do
      expect(wrapper.lines("a\n\nb\n", width: 100)).to eq(['a', '', 'b'])
    end

    it 'replaces characters outside Windows-1252 with a question mark' do
      expect(wrapper.lines("ﬁm ✓", width: 100)).to eq(['?m ?'])
    end

    it 'keeps trailing spaces only on a line ended by a line break' do
      expect(wrapper.lines("centro  \nfim  ", width: 100)).to eq(['centro  ', 'fim'])
    end
  end

  describe '#single_line_width' do
    # O Prawn mede a largura natural da célula byte a byte no UTF-8: "ç" conta como "Ã" + "§".
    it 'measures accented characters by their UTF-8 bytes' do
      expect(wrapper.single_line_width('ç')).to be_within(0.001).of(12.23)
      expect(wrapper.single_line_width('c')).to be_within(0.001).of(5.0)
    end
  end

  describe '#spaced_chunks' do
    it 'keeps a line without kerning pairs in a single chunk without adjustment' do
      expect(wrapper.spaced_chunks('um dois')).to eq([['um dois', nil, nil]])
    end

    it 'spreads the kerning of the line over its spaces when that is enough' do
      chunks = wrapper.spaced_chunks('tarefa de casa')

      expect(chunks.size).to eq(1)
      expect(chunks.first[0]).to eq('tarefa de casa')
      expect(chunks.first[1]).to be < 0
    end

    it 'tightens a word with strong inner kerning so it does not reach the next one' do
      chunks = wrapper.spaced_chunks('AVALIAÇÃO TATUAGEM')

      expect(chunks.map(&:first)).to eq(['AVALIAÇÃO', ' ', 'TATUAGEM'])
      expect(chunks[0][2]).to be < 0
      expect(chunks[2][2]).to be < 0
    end

    # O início de cada palavra fica onde o Prawn a desenha: no HTML a posição é a largura sem
    # kerning do que vem antes mais os ajustes de espaço já aplicados.
    it 'places each word where Prawn draws it' do
      line = 'LÍNGUA PORTUGUESA – CAMPOS DE ATUAÇÃO'
      font = Prawn::Document.new.font('Helvetica')
      encoded = line.encode(Encoding::Windows_1252)
      index = 0
      adjustments = 0.0

      wrapper.spaced_chunks(line).each do |text, word_spacing, letter_spacing|
        unless text.start_with?(' ')
          drawn = font.compute_width_of(encoded[0...index], size: 10) + adjustments
          prawn = font.compute_width_of(encoded[0..index], size: 10, kerning: true) -
                  font.compute_width_of(encoded[index], size: 10)
          expect(drawn).to be_within(0.02).of(prawn)
        end

        adjustments += ((word_spacing || 0) * text.count(' ')) + ((letter_spacing || 0) * text.length)
        index += text.length
      end
    end
  end
end
