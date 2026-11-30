# Conta em quantas linhas um texto quebra numa célula de relatório HTML gerado pelo motor pluto.
#
# A quebra é simulada com a métrica AFM da Helvetica do Prawn, no tamanho informado (8pt por padrão),
# sem ajuste entre pares de letras. A Liberation Sans que o motor de PDF embute tem as mesmas larguras
# de glifo, mas o motor aplica o ajuste entre pares dela (T-A, P-A, o espaço junto de A), que estreita a
# linha: perto do limite da célula a simulação pode prever uma linha a mais do que o motor desenha. A
# regra de quebra é a do CSS das células (`overflow-wrap: break-word`): quebra nos espaços e depois de
# hífen entre letras, e um trecho que não cabe sozinho na linha é partido entre letras. Outras
# oportunidades de quebra do motor (meia-risca colada, pontuação seguida de letra) não são simuladas.
class ReportTextLineCounter
  DEFAULT_FONT_SIZE = 8

  def initialize(width:, bold: false, size: DEFAULT_FONT_SIZE)
    @width = width
    @bold = bold
    @size = size
  end

  def lines_count(text)
    lines = 0
    line = ''

    break_segments(text.to_s).each do |segment, starts_word|
      separator = line.empty? || !starts_word ? '' : ' '
      candidate = "#{line}#{separator}#{segment}"

      if fits?(candidate)
        line = candidate
      else
        lines += 1 unless line.empty?
        broken_lines, line = break_word(segment)
        lines += broken_lines
      end
    end

    lines + 1
  end

  private

  # Trechos entre oportunidades de quebra, cada um com a indicação de se começa uma palavra. O
  # motor também quebra depois de um hífen entre letras ("auto-" numa linha, "avaliação" na
  # seguinte): o trecho depois do hífen emenda no anterior sem espaço.
  def break_segments(text)
    text.split.flat_map do |word|
      word.split(/(?<=[[:alpha:]]-)(?=[[:alpha:]])/).each_with_index.map { |segment, index| [segment, index.zero?] }
    end
  end

  # Parte entre letras o trecho que começa uma linha nova. Devolve quantas linhas ele completou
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

    font.compute_width_of(encoded, size: @size)
  end

  def font
    @font ||= Prawn::Document.new.tap { |document| document.font('Helvetica', style: @bold ? :bold : :normal) }.font
  end
end
