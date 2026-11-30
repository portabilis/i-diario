# Observações de eventos extraescolares do registro de frequência: os eventos extraescolares marcados
# para o registro com alguma data no período do relatório.
#
# O texto ocupa uma faixa de duas linhas acima da legenda, na última página. Texto acima de
# OWN_PAGE_TEXT_LENGTH caracteres vai inteiro para uma página própria, e o que não couber nas duas
# linhas da faixa continua nessa página. A faixa tem a largura da página da view
# (`AttendanceRecordReportPaginator::PAGE_WIDTH`) e esconde o que passar da segunda linha, então o
# corte é medido nessa largura, com a mesma simulação de quebra do paginador.
class AttendanceRecordExtraSchoolEvents
  OWN_PAGE_TEXT_LENGTH = 485
  BAND_LINES = 2

  def initialize(school_calendar:, start_at:, end_at:)
    @school_calendar = school_calendar
    @period = start_at.to_date..end_at.to_date
  end

  def text
    return if events.empty?

    @text ||= events.map { |event| "#{event.description}: #{event_dates(event)}" }.join(', ')
  end

  # Devolve [texto da faixa da última página, texto da página própria]; qualquer um pode ser nil.
  def band_and_page_texts
    return [nil, nil] if text.nil?
    return [nil, text] if text.size > OWN_PAGE_TEXT_LENGTH
    return [text, nil] if fits_in_band?(text)

    band_length = band_break_positions.reverse.find { |position| fits_in_band?(text[0, position]) }
    return [nil, text] unless band_length

    [text[0, band_length], text[band_length..].lstrip]
  end

  private

  def events
    @events ||= @school_calendar.events.select do |event|
      event.event_type == EventTypes::EXTRA_SCHOOL &&
        event.show_in_frequency_record &&
        (event.start_date..event.end_date).overlaps?(@period)
    end
  end

  def event_dates(event)
    return event.start_date.strftime('%d/%m/%Y') if event.start_date == event.end_date

    "#{event.start_date.strftime('%d/%m/%Y')} à #{event.end_date.strftime('%d/%m/%Y')}"
  end

  # Posições dos espaços do texto: a faixa termina numa palavra inteira.
  def band_break_positions
    positions = []
    text.scan(/\s+/) { positions << Regexp.last_match.begin(0) }
    positions
  end

  def fits_in_band?(band_text)
    band_line_counter.lines_count(band_text) <= BAND_LINES
  end

  def band_line_counter
    @band_line_counter ||= ReportTextLineCounter.new(width: AttendanceRecordReportPaginator::PAGE_WIDTH)
  end
end
