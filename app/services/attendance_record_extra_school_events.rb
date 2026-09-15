# Observações de eventos extraescolares do registro de frequência: os eventos extraescolares marcados
# para o registro com alguma data no período do relatório.
#
# O texto ocupa uma faixa de duas linhas acima da legenda, na última página. Texto acima de
# OWN_PAGE_TEXT_LENGTH caracteres vai inteiro para uma página própria, e o que não couber nas duas
# linhas da faixa continua nessa página. As duas linhas são medidas com a métrica do relatório impresso
# (Helvetica 8pt em 825pt de largura), para a quebra sair no mesmo ponto.
class AttendanceRecordExtraSchoolEvents
  OWN_PAGE_TEXT_LENGTH = 485
  BAND_WIDTH = 825
  BAND_HEIGHT = 20
  FONT_SIZE = 8

  def initialize(school_calendar:, start_at:, end_at:)
    @school_calendar = school_calendar
    @period = start_at.to_date..end_at.to_date
  end

  def any?
    events.any?
  end

  def text
    return if events.empty?

    @text ||= events.map { |event| "#{event.description}: #{event_dates(event)}" }.join(', ')
  end

  # Devolve [texto da faixa da última página, texto da página própria]; qualquer um pode ser nil.
  def band_and_page_texts
    return [nil, nil] if text.nil?
    return [nil, text] if text.size > OWN_PAGE_TEXT_LENGTH

    remaining = band_text_box.render(dry_run: true).to_s
    return [text, nil] if remaining.empty?

    [text[0, text.size - remaining.size].rstrip, remaining]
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

  def band_text_box
    Prawn::Text::Box.new(
      text,
      document: Prawn::Document.new(page_layout: :landscape),
      at: [0, BAND_HEIGHT],
      width: BAND_WIDTH,
      height: BAND_HEIGHT,
      size: FONT_SIZE,
      overflow: :truncate
    )
  end
end
