# frozen_string_literal: true

# Larguras das seis colunas do cabeçalho do registro de frequência (brasão, entidade, turma em duas
# colunas, ano letivo e período/professor), calculadas pelo Prawn sobre uma tabela com as mesmas células:
# cada coluna parte da largura do seu texto numa linha e, quando a soma passa da página, todas encolhem
# na proporção do que têm acima do mínimo; quando sobra, todas expandem. O mínimo de uma coluna é a
# largura explícita das células dela (brasão, turma, disciplina e professor) ou, sem ela, um caractere.
#
# O Prawn mede com a mesma métrica de fonte da simulação de quebra de linha (`ReportTextLineCounter`).
# Os textos e tamanhos abaixo repetem os da view `attendance_record_report/report.html.erb`.
class AttendanceRecordReportHeaderLayout
  PAGE_WIDTH = 813.54
  # Larguras usadas quando o Prawn não consegue acomodar os textos na página.
  FALLBACK_WIDTHS = [70.0, 343.55, 50.0, 50.0, 100.0, 200.0].freeze
  LOGO_WIDTH = 70
  CLASSROOM_WIDTH = 100
  DISCIPLINE_WIDTH = 200
  TEACHER_WIDTH = 200

  attr_reader :entity_texts, :classroom, :discipline, :teacher

  def initialize(entity_texts:, classroom:, year:, period:, discipline:, teacher:)
    @entity_texts = entity_texts
    @classroom = classroom
    @year = year
    @period = period
    @discipline = discipline
    @teacher = teacher
  end

  def column_widths
    @column_widths ||= begin
      table_column_widths.map { |width| width.round(2) }
    rescue Prawn::Errors::CannotFit
      FALLBACK_WIDTHS
    end
  end

  def entity_width
    column_widths[1]
  end

  # Largura das duas colunas da turma juntas.
  def classroom_width
    column_widths[2] + column_widths[3]
  end

  # A disciplina ocupa as duas colunas da turma e a do ano letivo.
  def discipline_width
    classroom_width + column_widths[4]
  end

  def teacher_width
    column_widths[5]
  end

  private

  def table_column_widths
    @document = Prawn::Document.new(page_size: 'A4', page_layout: :landscape)

    @document.make_table(table_data, width: PAGE_WIDTH).column_widths
  end

  def table_data
    [
      [cell('Registro de frequência', size: 12, font_style: :bold, colspan: 6)],
      [cell('', width: LOGO_WIDTH, rowspan: 4), entity_cell,
       label_cell('Turma', width: CLASSROOM_WIDTH, colspan: 2), label_cell('Ano letivo'), label_cell('Período')],
      [value_cell(@classroom, colspan: 2), value_cell(@year), value_cell(@period)],
      [label_cell('Disciplina', width: DISCIPLINE_WIDTH, colspan: 3), label_cell('Professor', width: TEACHER_WIDTH)],
      [value_cell(@discipline, colspan: 3), value_cell(@teacher)]
    ]
  end

  def entity_cell
    cell(@entity_texts.join("\n"),
         size: 12, leading: 1.5, align: :center, valign: :center, rowspan: 4, padding: [6, 0, 8, 0])
  end

  def label_cell(content, **options)
    cell(content, size: 8, font_style: :bold, padding: [2, 2, 4, 4], **options)
  end

  def value_cell(content, **options)
    cell(content, size: 10, padding: [0, 2, 4, 4], **options)
  end

  def cell(content, **options)
    @document.make_cell(content: printable(content), **options)
  end

  # A fonte padrão do Prawn só tem os caracteres do Windows-1252; os demais são medidos como "W", a
  # letra mais larga, como na simulação de quebra de linha.
  def printable(text)
    text.to_s.encode(Encoding::Windows_1252, undef: :replace, invalid: :replace, replace: 'W').encode(Encoding::UTF_8)
  end
end
