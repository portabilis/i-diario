# Corta o título de uma coluna de relatório HTML para caber num número máximo de linhas,
# terminando em reticências.
#
# As linhas são contadas pelo `ReportTextLineCounter` com a Helvetica Bold, a fonte do cabeçalho
# de coluna. Se a quebra real do motor passar do limite, o `max-height` da view corta a linha que
# sobra.
class ColumnTitleTruncator
  ELLIPSIS = '…'.freeze

  def initialize(width:, max_lines:)
    @line_counter = ReportTextLineCounter.new(width: width, bold: true)
    @max_lines = max_lines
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
    @line_counter.lines_count(text)
  end
end
