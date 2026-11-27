# frozen_string_literal: true

# Larguras das colunas do cabeçalho do registro de frequência. A coluna da entidade, do órgão e da
# escola ocupa só a largura do texto mais largo, até um máximo, e o que sobra passa para a coluna do
# professor, para o nome dele ficar em uma linha sempre que a escola tem nome curto. As medidas
# repetem as da view `attendance_record_report/report.html.erb`.
class AttendanceRecordReportHeaderLayout
  ENTITY_MAX_WIDTH = 343.55
  ENTITY_MIN_WIDTH = 150.0
  ENTITY_FONT_SIZE = 12
  # Borda e folga contra a diferença de arredondamento entre a medida e o motor de PDF.
  ENTITY_WIDTH_MARGIN = 4.0
  TEACHER_BASE_WIDTH = 200.0

  def initialize(entity_texts)
    @entity_texts = entity_texts
  end

  def entity_width
    @entity_width ||= begin
      counter = ReportTextLineCounter.new(width: ENTITY_MAX_WIDTH, size: ENTITY_FONT_SIZE)
      widest = @entity_texts.map { |text| counter.text_width(text.to_s) }.max.to_f

      (widest + ENTITY_WIDTH_MARGIN).clamp(ENTITY_MIN_WIDTH, ENTITY_MAX_WIDTH).round(2)
    end
  end

  def teacher_width
    (TEACHER_BASE_WIDTH + ENTITY_MAX_WIDTH - entity_width).round(2)
  end
end
