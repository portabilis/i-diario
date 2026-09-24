# Corta o título de uma coluna de relatório HTML para caber num número máximo de linhas,
# terminando em reticências.
#
# A quebra é simulada com a métrica da Helvetica Bold do Prawn. A Liberation Sans Bold que o
# motor de PDF embute tem as mesmas larguras de glifo, e o motor não aplica ajuste entre pares de
# letras, então as linhas saem nos mesmos pontos. A regra de quebra é a do CSS da coluna
# (`overflow-wrap: break-word`): quebra nos espaços, e uma palavra que não cabe sozinha na linha
# é partida entre letras.
class ColumnTitleTruncator
  ELLIPSIS = '…'.freeze

  def initialize(width:, max_lines:, font_size: 8)
    @width = width
    @max_lines = max_lines
    @font_size = font_size
  end

  def truncate(text)
    text = text.to_s.squish

    return text if lines_count(text) <= @max_lines

    # A quantidade de linhas cresce com o tamanho do prefixo: a busca binária acha o maior
    # prefixo que, com as reticências, ainda cabe.
    length = (0...text.length).bsearch { |size| lines_count(with_ellipsis(text, size + 1)) > @max_lines } || 0

    with_ellipsis(text, length)
  end

  private

  def with_ellipsis(text, size)
    "#{text[0, size].rstrip}#{ELLIPSIS}"
  end

  def lines_count(text)
    lines = 0
    line = ''

    text.split.each do |word|
      candidate = line.empty? ? word : "#{line} #{word}"

      if fits?(candidate)
        line = candidate
      else
        lines += 1 unless line.empty?
        broken_lines, line = break_word(word)
        lines += broken_lines
      end
    end

    lines + 1
  end

  # Parte entre letras a palavra que começa uma linha nova. Devolve quantas linhas ela completou
  # e o trecho que sobra na linha em aberto.
  def break_word(word)
    lines = 0
    line = ''

    word.each_char do |char|
      if fits?(line + char)
        line += char
      else
        lines += 1
        line = char
      end
    end

    [lines, line]
  end

  def fits?(text)
    width_of(text) <= @width
  end

  # A fonte AFM mede em Windows-1252: sem a conversão, cada byte de uma letra acentuada em UTF-8
  # é medido como um caractere, e "ç" sai com mais que o dobro da largura de "c". Caractere fora
  # dessa tabela (emoji, símbolo matemático) é medido como "W", a letra mais larga, para a
  # simulação nunca prever menos linhas do que o motor desenha.
  def width_of(text)
    encoded = text.encode(Encoding::Windows_1252, undef: :replace, invalid: :replace, replace: 'W')

    font.compute_width_of(encoded, size: @font_size)
  end

  def font
    @font ||= Prawn::Document.new.tap { |document| document.font('Helvetica', style: :bold) }.font
  end
end
