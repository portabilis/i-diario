module DisciplineContentRecordReportHelper
  # Uma linha de texto já quebrada, em trechos [texto, espaço entre palavras, espaço entre letras]:
  # o trecho com espaçamento sai num span com o estilo, o trecho sem sai como texto puro.
  def content_record_report_line(chunks)
    safe_join(chunks.map { |chunk, word_spacing, letter_spacing| spaced_chunk(chunk, word_spacing, letter_spacing) })
  end

  private

  def spaced_chunk(chunk, word_spacing, letter_spacing)
    return chunk unless word_spacing || letter_spacing

    style = []
    style << "word-spacing:#{word_spacing}pt" if word_spacing
    style << "letter-spacing:#{letter_spacing}pt" if letter_spacing

    content_tag(:span, chunk, style: style.join(';'))
  end
end
