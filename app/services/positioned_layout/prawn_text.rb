module PositionedLayout
  # Medida de texto pelo próprio Prawn, para o relatório convertido quebrar e paginar o texto com
  # formatação (negrito, itálico, sublinhado, parágrafos, tamanho de fonte) exatamente como o
  # relatório impresso. O texto passa pelo mesmo parser de `inline_format` e pela mesma caixa de
  # texto do Prawn, em dry run: nada é desenhado, e cada fragmento sai com o texto, a fonte e a
  # posição em que o Prawn o desenharia.
  #
  # O parser do Prawn só entende parte do HTML: as tags que ele não conhece sairiam como texto (sem
  # o "<"), e das entidades ele só converte "&lt;", "&gt;" e "&amp;". O `inline_markup` leva o HTML
  # do editor para o que o parser entende antes da medida.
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

    # Tags que o parser do Prawn interpreta; as demais ele imprime como texto.
    PRAWN_TAG = %r{\A<(/?(b|i|u|p|strong|em|sub|sup|strikethrough)|br\s*/?|/?(a|link|color|font)(\s[^<>]*)?)>\z}i.freeze
    # Tags do editor de texto que viram parágrafo ou quebra de linha; as demais da lista somem.
    BLOCK_ELEMENTS = %w[div li h1 h2 h3 h4 h5 h6 blockquote pre tr].freeze
    INLINE_ELEMENTS = %w[
      span img o:p script style table tbody thead tfoot td th ul ol s strike del ins small big center
      section article header footer nav label meta col colgroup caption mark abbr cite q dl dt dd figure
      figcaption iframe video audio source object embed code
    ].freeze
    HTML_TAG = %r{<(/?)([a-zA-Z][a-zA-Z0-9]*(?::[a-zA-Z][a-zA-Z0-9]*)?)(?:\s[^<>]*)?/?>}.freeze
    TAG_OR_TEXT = /<[^<>]*>|[^<]+|</.freeze
    # Script e estilo colados no editor: o conteúdo não é texto do plano.
    HIDDEN_ELEMENT = %r{<(script|style)[\s>].*?</\1\s*>}im.freeze

    # Converte o HTML gravado pelo editor de texto no que o parser do Prawn entende, para nada sair
    # impresso como código: tag com atributos vira a tag simples, bloco (div, item de lista) vira
    # parágrafo, as demais tags de HTML somem, e as entidades viram o caractere. "<", ">" e "&"
    # do texto chegam ao parser escapados, como ele espera; texto entre "<" e ">" que não é tag de
    # HTML (um endereço, por exemplo) continua impresso. Caractere que a fonte embutida não tem sai
    # como "?".
    def self.inline_markup(html)
      html.to_s.gsub(HIDDEN_ELEMENT, '').scan(TAG_OR_TEXT).map { |token| markup_token(token) }.join
          .encode(Encoding::Windows_1252, invalid: :replace, undef: :replace, replace: '?')
          .encode(Encoding::UTF_8)
    end

    def self.markup_token(token)
      return escape(decode_entities(token)) unless token.start_with?('<')
      return token if token.match?(PRAWN_TAG)

      match = token.match(HTML_TAG)
      return escape(token) unless match && match[0] == token

      html_tag(match[1], match[2].downcase, token)
    end

    def self.html_tag(closing, name, token)
      return "<#{closing}#{name}>" if %w[b i u p strong em sub sup].include?(name)
      return "<#{closing}p>" if BLOCK_ELEMENTS.include?(name)
      return '<br>' if name == 'hr'
      return '' if INLINE_ELEMENTS.include?(name)

      escape(token)
    end

    # Todas as entidades de HTML, inclusive as nomeadas ("&nbsp;", "&ndash;"); o espaço que não
    # quebra vira espaço comum.
    def self.decode_entities(text)
      return text unless text.include?('&')

      Nokogiri::HTML::DocumentFragment.parse(text).text.tr("\u00A0", ' ')
    end

    def self.escape(text)
      text.gsub('&', '&amp;').gsub('<', '&lt;').gsub('>', '&gt;')
    end
    private_class_method :markup_token, :html_tag, :decode_entities, :escape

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
      # O font_size com bloco devolve o corpo restaurado, não o valor do bloco.
      line_gap = nil
      @document.font_size(size) { line_gap = @document.font.line_gap }
      height = limit - line_gap - FIT_TOLERANCE
      return if height.negative?

      length = prefix_length(height, width, size)
      loop do
        prefix = text[0, length]
        box = plain_box(prefix, width: width, height: height, size: size)
        return unless box.everything_printed?
        return box.height + box.line_gap.to_f + box.leading if prefix.length == text.length

        length *= 2
      end
    end

    # Caixa de texto com `inline_format`, como o `text_box` do Prawn: os fragmentos que cabem na
    # altura, com o x a partir da esquerda da caixa, a linha de base a partir do topo dela e o
    # endereço do link (`<a href>`), e o que sobrou, no formato de fragmentos do Prawn.
    #
    # Como em `plain_height`, a caixa recebe só os primeiros fragmentos, um pouco mais do que cabe,
    # e o resto volta junto com o que sobrou. O corte fica entre fragmentos e só vale quando sobra
    # mais que PREFIX_MARGIN caracteres depois da última linha: a quebra de uma linha depende do
    # começo da seguinte.
    def formatted_box(text, width:, height:, size:)
      array = text.is_a?(Array) ? text : @document.text_formatter.format(text.to_s)
      chars = prefix_length(height, width, size)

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

    # Tamanho do primeiro começo medido. Fica em pelo menos 1: sem altura, a conta dá zero ou menos,
    # e o começo, que dobra a cada volta, nunca chegaria ao texto inteiro.
    def prefix_length(height, width, size)
      [(PREFIX_CHARS_PER_AREA * height * width / (size**2)).ceil, 1].max
    end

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
          underline: fragment.styles.include?(:underline), link: fragment.link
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
