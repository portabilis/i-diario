module PositionedLayout
  # Quebra texto em linhas exatamente como a célula de tabela do Prawn (fontes embutidas Helvetica,
  # Windows-1252), sem passar pela maquinaria de fragmentos do Prawn, que é o que custa caro em
  # texto longo. Serve aos relatórios em HTML que precisam paginar igual ao relatório em Prawn:
  # a quebra e a altura das linhas são calculadas aqui e o HTML só desenha as linhas prontas.
  #
  # Reproduz Prawn::Text::Formatted::LineWrap com uma única formatação por texto: o texto é
  # dividido em parágrafos por "\n", cada linha começa sem espaços à esquerda, os pedaços entram
  # enquanto couberem (largura com kerning) e uma palavra sozinha mais larga que a linha quebra
  # por caractere.
  class TextWrapper
    # Altura da linha de texto em relação ao corpo: ascendente + descendente + entrelinha da AFM. O
    # itálico da Helvetica tem as medidas verticais da regular, e o negrito-itálico as do negrito.
    LINE_HEIGHT_RATIO = {
      normal: 1.156,
      bold: 1.19,
      italic: 1.156,
      bold_italic: 1.19
    }.freeze

    SOFT_HYPHEN = "\u00AD".encode(Encoding::Windows_1252).freeze
    HYPHEN = '-'.freeze
    WHITESPACE = ' \\t'.freeze
    BREAK_CHARS = "#{WHITESPACE}#{SOFT_HYPHEN}#{HYPHEN}".freeze
    SCAN_PATTERN = Regexp.new(
      "[^#{BREAK_CHARS}]+#{SOFT_HYPHEN}|" \
      "[^#{BREAK_CHARS}]+#{HYPHEN}+|" \
      "[^#{BREAK_CHARS}]+|" \
      "[#{WHITESPACE}]+|" \
      "#{HYPHEN}+[^#{BREAK_CHARS}]*|" \
      "#{SOFT_HYPHEN}"
    )
    WORD_DIVISION_PATTERN = Regexp.new("\\s|[#{SOFT_HYPHEN}#{HYPHEN}]")
    PARAGRAPH_PATTERN = Regexp.new("[^\n]+|\n".encode(Encoding::Windows_1252))
    NEWLINE = "\n".encode(Encoding::Windows_1252).freeze
    # Caracteres a que o CSS aplica o espaçamento entre palavras.
    WORD_SEPARATORS = [' ', "\u00A0"].freeze
    TOKEN_PATTERN = /[ \u00A0]+|[^ \u00A0]+/.freeze
    UNIFORM_SPACING_TOLERANCE = 0.5
    LETTER_SPACING_THRESHOLD = 0.3

    def self.line_height(size, style = :normal)
      LINE_HEIGHT_RATIO.fetch(style) * size
    end

    def initialize(size:, style: :normal)
      @size = size
      @font = Prawn::Document.new.font('Helvetica', style: style)
      @width_cache = {}
      @kerning_cache = {}
    end

    # Linhas de texto na largura útil informada, como o Prawn as imprime: com o hífen condicional só
    # no fim da linha e sem os espaços à direita, a não ser na linha que termina numa quebra
    # explícita ("\n"), em que o Prawn os mantém e os conta ao centralizar. Texto vazio não tem
    # linha nenhuma; texto só com espaços tem uma linha vazia. Caractere fora do Windows-1252 sai
    # como "?", como no Prawn.
    def lines(text, width:)
      fragments = encode(text).scan(PARAGRAPH_PATTERN)
      return [] if fragments.empty?

      wrapped = []
      wrapped << next_line(fragments, width) until fragments.empty?
      wrapped.map { |line, newline_ended| printable(line, keep_trailing_spaces: newline_ended) }
    end

    # Largura do texto numa linha só, sem kerning: a medida que o Prawn usa para distribuir a
    # largura da tabela entre as colunas. Ele mede o texto ainda em UTF-8, byte a byte, então um
    # caractere acentuado conta como dois glifos do Windows-1252 (o "ç" mede como "Ã§").
    def single_line_width(text)
      @font.compute_width_of(text.to_s, size: @size)
    end

    # Divide a linha em trechos [texto, espaço entre palavras, espaço entre letras] (em pontos) que
    # põem cada palavra onde o Prawn a desenha. O Prawn aplica o kerning da Helvetica; o HTML é
    # desenhado sem kerning. A diferença acumulada vai para os espaços entre palavras; a palavra
    # cujo kerning interno passa de LETTER_SPACING_THRESHOLD encolhe pelo espaço entre letras, senão
    # ela fica mais larga que no Prawn e encosta na seguinte. Quando nenhuma palavra precisa disso e
    # um ajuste igual em todos os espaços deixa cada palavra a menos de UNIFORM_SPACING_TOLERANCE,
    # a linha sai num trecho só.
    def spaced_chunks(line)
      shifts = kerning_shifts(encode(line))
      tokens = line.scan(TOKEN_PATTERN)
      separators = tokens.select { |token| separator?(token) }.sum(&:length)
      tight = tight_words?(tokens, shifts)

      return [[line, nil, nil]] if separators.zero? && !tight
      return [[line, spacing(shifts.last / separators), nil]] if !tight && uniform_spacing_fits?(tokens, shifts,
                                                                                                 separators)

      detailed_chunks(tokens, shifts)
    end

    private

    # Monta uma linha consumindo fragmentos do início da lista. O que não coube volta para a
    # frente da lista e começa a linha seguinte.
    # Devolve a linha e se ela terminou numa quebra explícita.
    def next_line(fragments, width)
      output = +''
      accumulated = 0

      until fragments.empty?
        fragment = fragments.shift
        line_empty = accumulated.zero?
        fragment = fragment.lstrip if line_empty && fragment != NEWLINE
        next if fragment.empty?
        return [output, true] if fragment == NEWLINE

        fitted, accumulated = fit_fragment(fragment, output, accumulated, width)
        output << fitted
        next if fitted.length == fragment.length

        fragments.unshift(fragment[fitted.length..-1])
        break
      end

      [output, false]
    end

    def fit_fragment(fragment, line_output, accumulated, width)
      fitted = +''

      fragment.scan(SCAN_PATTERN) do |segment|
        segment_width = width_of(segment)

        unless accumulated + segment_width <= width
          more_than_one_word = "#{line_output}#{fitted}".match?(WORD_DIVISION_PATTERN)
          accumulated = fit_chars(segment, fitted, accumulated, width) unless more_than_one_word
          raise Prawn::Errors::CannotFit if fitted.empty? && line_output.empty?

          return [fitted, accumulated]
        end

        accumulated += segment_width
        accumulated -= width_of(SOFT_HYPHEN) if segment.end_with?(SOFT_HYPHEN)
        fitted << segment
      end

      [fitted, accumulated]
    end

    def fit_chars(segment, fitted, accumulated, width)
      segment.each_char do |char|
        char_width = @font.compute_width_of(char, size: @size)
        break unless accumulated + char_width <= width

        accumulated += char_width
        fitted << char
      end

      accumulated
    end

    # O início de cada palavra depende só do deslocamento acumulado até ela; a palavra com espaço
    # entre letras já compensa o próprio kerning, e o espaço seguinte compensa o resto.
    def detailed_chunks(tokens, shifts)
      position = 0
      compensated = 0.0

      tokens.map do |token|
        stop = position + token.length
        chunk, compensated =
          if separator?(token)
            separator_chunk(token, shifts[stop], compensated)
          else
            word_chunk(token, word_kerning(shifts, position, stop), compensated)
          end
        position = stop
        chunk
      end
    end

    # Os espaços levam a palavra seguinte até a posição do Prawn, descontado o que as palavras
    # anteriores já compensaram.
    def separator_chunk(token, target_shift, compensated)
      per_separator = (target_shift - compensated) / token.length
      [[token, spacing(per_separator), nil], compensated + (per_separator * token.length)]
    end

    def word_chunk(token, inner_kerning, compensated)
      return [[token, nil, nil], compensated] unless tight_word?(inner_kerning)

      letter_spacing = inner_kerning / token.length
      [[token, nil, spacing(letter_spacing)], compensated + inner_kerning]
    end

    def uniform_spacing_fits?(tokens, shifts, separators)
      uniform = shifts.last / separators
      position = 0
      passed = 0

      tokens.all? do |token|
        position += token.length
        passed += token.length if separator?(token)
        !separator?(token) || (shifts[position] - (uniform * passed)).abs < UNIFORM_SPACING_TOLERANCE
      end
    end

    def tight_words?(tokens, shifts)
      position = 0
      tokens.any? do |token|
        stop = position + token.length
        tight = !separator?(token) && tight_word?(word_kerning(shifts, position, stop))
        position = stop
        tight
      end
    end

    # Kerning entre as letras da palavra, sem o par que a liga ao caractere anterior.
    def word_kerning(shifts, start, stop)
      shifts[stop - 1] - shifts[start]
    end

    def tight_word?(inner_kerning)
      inner_kerning.abs >= LETTER_SPACING_THRESHOLD
    end

    def separator?(token)
      WORD_SEPARATORS.include?(token[0])
    end

    def spacing(value)
      value.round(3) unless value.abs < 0.001
    end

    # Deslocamento acumulado pelo kerning antes de cada caractere (e depois do último), em pontos.
    def kerning_shifts(encoded)
      shifts = []
      shift = 0.0
      previous = nil

      encoded.each_byte do |byte|
        shift += kerning_pair(previous, byte) if previous
        shifts << shift
        previous = byte
      end

      shifts << shift
    end

    def kerning_pair(first, second)
      @kerning_cache[[first, second]] ||= begin
        pair = [first, second].pack('C*').force_encoding(Encoding::Windows_1252)
        @font.compute_width_of(pair, size: @size, kerning: true) - @font.compute_width_of(pair, size: @size)
      end
    end

    def width_of(segment)
      @width_cache[segment] ||= @font.compute_width_of(segment, size: @size, kerning: true)
    end

    def encode(text)
      text.to_s.encode(Encoding::Windows_1252, invalid: :replace, undef: :replace, replace: '?')
    end

    def printable(line, keep_trailing_spaces:)
      text = keep_trailing_spaces ? line : line.rstrip
      text = text[0..-2].delete(SOFT_HYPHEN) + text[-1] if text.length > 1
      text.encode(Encoding::UTF_8)
    end
  end
end
