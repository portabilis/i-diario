# frozen_string_literal: true

# Larguras das colunas do cabeçalho do registro de frequência. As colunas partem de uma largura-base
# (escola 343,55pt, turma 100pt, professor 200pt) e as de turma e professor crescem só o que o nome
# precisa para caber em uma linha, até a largura natural do texto. O que elas ganham sai da coluna da
# entidade, do órgão e da escola, que não passa da palavra mais larga dela; se o nome precisar de mais
# que isso, o texto quebra em mais linhas. As medidas repetem as da view
# `attendance_record_report/report.html.erb`.
class AttendanceRecordReportHeaderLayout
  ENTITY_BASE_WIDTH = 343.55
  ENTITY_FONT_SIZE = 12
  CLASSROOM_BASE_WIDTH = 100.0
  YEAR_WIDTH = 100.0
  TEACHER_BASE_WIDTH = 200.0
  VALUE_FONT_SIZE = 10
  # Espaçamento lateral e borda da célula de valor, e folga contra a diferença de arredondamento
  # entre a medida e o motor de PDF.
  VALUE_CELL_SPACING = 6.5
  SAFETY_MARGIN = 1.0

  def initialize(entity_texts:, classroom:, teacher:)
    @entity_texts = entity_texts
    @classroom = classroom
    @teacher = teacher
  end

  def entity_width
    (ENTITY_BASE_WIDTH - classroom_growth - teacher_growth).round(2)
  end

  # Largura das duas colunas da turma juntas.
  def classroom_width
    (CLASSROOM_BASE_WIDTH + classroom_growth).round(2)
  end

  def teacher_width
    (TEACHER_BASE_WIDTH + teacher_growth).round(2)
  end

  # A disciplina ocupa as duas colunas da turma e a do ano letivo.
  def discipline_width
    (classroom_width + YEAR_WIDTH).round(2)
  end

  private

  def classroom_growth
    growth.first
  end

  def teacher_growth
    growth.last
  end

  def growth
    @growth ||= begin
      wanted = [wanted_growth(@classroom, CLASSROOM_BASE_WIDTH), wanted_growth(@teacher, TEACHER_BASE_WIDTH)]
      total = wanted.sum
      scale = total > available_growth ? available_growth / total : 1.0

      wanted.map { |value| value * scale }
    end
  end

  def wanted_growth(text, base_width)
    [value_counter.text_width(text.to_s) + VALUE_CELL_SPACING + SAFETY_MARGIN - base_width, 0].max
  end

  # Quanto a coluna da entidade pode ceder: até a palavra mais larga do texto dela.
  def available_growth
    @available_growth ||= [ENTITY_BASE_WIDTH - entity_minimum_width, 0].max
  end

  def entity_minimum_width
    counter = ReportTextLineCounter.new(width: ENTITY_BASE_WIDTH, size: ENTITY_FONT_SIZE)
    widest_word = @entity_texts.flat_map { |text| text.to_s.split }.map { |word| counter.text_width(word) }.max.to_f

    widest_word + SAFETY_MARGIN
  end

  def value_counter
    @value_counter ||= ReportTextLineCounter.new(width: ENTITY_BASE_WIDTH, size: VALUE_FONT_SIZE)
  end
end
