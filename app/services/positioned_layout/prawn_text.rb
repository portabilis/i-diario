module PositionedLayout
  # Medida de texto pelo próprio Prawn, para o relatório convertido quebrar e paginar o texto com
  # formatação (negrito, itálico, sublinhado, parágrafos, tamanho de fonte) exatamente como o
  # relatório impresso. O texto passa pelo mesmo parser de `inline_format` e pela mesma caixa de
  # texto do Prawn, em dry run: nada é desenhado, e cada fragmento sai com o texto, a fonte e a
  # posição em que o Prawn o desenharia.
  #
  # O parser do Prawn só entende parte do HTML: as tags que ele não conhece saem como texto (sem o
  # "<"), e das entidades só "&lt;", "&gt;" e "&amp;" são convertidas, como no relatório impresso.
  class PrawnText
    STYLES = {
      'Helvetica' => :normal,
      'Helvetica-Bold' => :bold,
      'Helvetica-Oblique' => :italic,
      'Helvetica-BoldOblique' => :bold_italic
    }.freeze

    # Folga que o Prawn usa ao conferir se mais uma linha cabe na caixa.
    FIT_TOLERANCE = 0.0001
    # Começo do texto medido na primeira tentativa, em caracteres por área da caixa dividida pelo
    # quadrado do corpo: um pouco mais do que cabe com a largura média das letras (meio corpo) e a
    # altura da linha (1,16 corpo), para quase sempre bastar uma medida.
    PREFIX_CHARS_PER_AREA = 2.0
    PREFIX_MARGIN = 500
    # O Prawn sublinha 1,25pt abaixo da linha de base, na largura do fragmento.
    UNDERLINE_OFFSET = 1.25

    def initialize
      @document = Prawn::Document.new(page_size: 'A4', margin: 0)
    end

    # Altura do texto sem formatação como o `height_of` do Prawn a mede (as tags contam como
    # texto), ou nil quando ela passa de `limit`.
    #
    # O `height_of` mede o texto inteiro, e a caixa do Prawn copia o resto do texto a cada linha:
    # chamado a cada página sobre o texto que sobrou, o custo cresce com o quadrado do tamanho do
    # texto. Aqui só um começo do texto é medido, com a altura limitada: as linhas de um começo
    # são as do texto inteiro, menos a última, que pode ter sido cortada no meio. Se o começo já
    # não cabe, o texto inteiro também não; se cabe e não é o texto todo, o começo dobra.
    def plain_height(text, width:, size:, limit:)
      text = text.to_s
      line_gap = @document.font_size(size) { @document.font.line_gap }
      height = limit - line_gap - FIT_TOLERANCE
      return if height.negative?

      length = (PREFIX_CHARS_PER_AREA * height * width / (size**2)).ceil
      loop do
        prefix = text[0, length]
        box = plain_box(prefix, width: width, height: height, size: size)
        return unless box.everything_printed?
        return box.height + box.line_gap.to_f + box.leading if prefix.length == text.length

        length *= 2
      end
    end

    # Caixa de texto com `inline_format`, como o `text_box` do Prawn: os fragmentos que cabem na
    # altura, com o x a partir da esquerda da caixa e a linha de base a partir do topo dela, e o
    # que sobrou, no formato de fragmentos do Prawn.
    #
    # Como em `plain_height`, a caixa recebe só os primeiros fragmentos, um pouco mais do que cabe,
    # e o resto volta junto com o que sobrou. O corte fica entre fragmentos e só vale quando sobra
    # mais que PREFIX_MARGIN caracteres depois da última linha: a quebra de uma linha depende do
    # começo da seguinte.
    def formatted_box(text, width:, height:, size:)
      array = text.is_a?(Array) ? text : @document.text_formatter.format(text.to_s)
      chars = (PREFIX_CHARS_PER_AREA * height * width / (size**2)).ceil

      loop do
        head, tail = split_fragments(array, chars)
        box = CapturingBox.new(head, document: @document, width: width, height: height, size: size, at: [0, 0])
        remaining = box.render(dry_run: true)
        if tail.empty? || remaining.sum { |fragment| fragment[:text].length } > PREFIX_MARGIN
          return { fragments: box.fragments, remaining: remaining + tail, height: box.height,
                   line_gap: box.line_gap.to_f }
        end

        chars *= 2
      end
    end

    private

    # Os primeiros fragmentos, até somar `chars` caracteres (pelo menos um), e o resto.
    def split_fragments(array, chars)
      count = 0
      size = array.index { |fragment| (count += fragment[:text].length) > chars } || array.size
      [array.first([size, 1].max), array.drop([size, 1].max)]
    end

    def plain_box(text, width:, height:, size:)
      box = Prawn::Text::Formatted::Box.new(
        [{ text: text }], document: @document, width: width, height: height, size: size, at: [0, height]
      )
      box.render(dry_run: true)
      box
    end

    # Formatted::Box que guarda cada fragmento no ponto em que o Prawn o desenharia. O
    # `draw_fragment` posiciona o fragmento também em dry run, com a fonte e o corpo dele já
    # aplicados ao documento.
    class CapturingBox < Prawn::Text::Formatted::Box
      def fragments
        @fragments ||= []
      end

      def draw_fragment(fragment, *args)
        super
        fragments << {
          text: utf8(fragment.text), x: fragment.left, baseline: -fragment.baseline, width: fragment.width,
          size: @document.font_size, style: STYLES.fetch(@document.font.name, :normal),
          underline: fragment.styles.include?(:underline)
        }
      end

      private

      # Com as fontes embutidas (AFM) o Prawn guarda o texto do fragmento em Windows-1252.
      def utf8(text)
        text.encoding == Encoding::UTF_8 ? text : text.encode(Encoding::UTF_8)
      end
    end
  end
end
