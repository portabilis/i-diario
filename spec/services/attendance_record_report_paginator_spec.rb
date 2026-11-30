require 'rails_helper'

RSpec.describe AttendanceRecordReportPaginator, type: :service do
  subject(:paginator) { paginator_for(report_header_values) }

  let(:display_header_on_all_pages) { false }
  let(:show_percentage) { false }
  let(:show_total_absences) { false }
  let(:second_teacher_signature) { false }
  let(:dependence_note) { false }
  let(:extra_school_events_band) { false }
  let(:report_header_texts) { ['Prefeitura Municipal', 'Secretaria Municipal de Educação', 'Escola Municipal'] }
  let(:report_header_values) do
    { classroom_description: '6º Ano D', year: '2026', period: 'De 02/03/2026 a 31/03/2026', discipline: 'Arte',
      teacher_name: 'MARIA DA SILVA' }
  end

  let(:one_line_row) { student_row('Aluno de teste com nome curto') }
  # O nome social ocupa duas linhas: o nome social e o nome de registro, que tem 202pt de largura
  # e cabe na célula do nome só quando o relatório não tem a coluna de percentual.
  let(:social_name_row) { student_row("CAROL \n Nome de registro: CAROLINA FONSECA DE ANDRADE") }
  # O nome de registro cabe na célula mais larga (240,39pt úteis) e quebra numa terceira linha na
  # mais estreita (204,39pt úteis).
  let(:wide_social_name_row) { student_row("CAROL \n Nome de registro: CAROLINA FONSECA DE ANDRADE SILVA") }
  # O nome de registro passa da largura da célula sem a coluna de percentual e quebra numa terceira linha.
  let(:three_lines_row) { student_row("QUIM \n Nome de registro: JOAQUIM PEREIRA DE ALBUQUERQUE NETO") }
  # O nome de registro tem 172,03pt: cabe numa linha nos 188,62pt úteis da célula com a coluna de
  # percentual e quebra em duas nos 170,62pt com as duas colunas automáticas.
  let(:boundary_name_row) { student_row("CARMEM \n Nome de registro: CARMEM FONSECA SOUZA") }

  def paginator_for(header_values)
    layout = AttendanceRecordReportHeaderLayout.new(
      entity_texts: report_header_texts, classroom: header_values[:classroom_description], year: header_values[:year],
      period: header_values[:period], discipline: header_values[:discipline], teacher: header_values[:teacher_name]
    )
    described_class.new(display_header_on_all_pages: display_header_on_all_pages, show_percentage: show_percentage,
                        show_total_absences: show_total_absences, second_teacher_signature: second_teacher_signature,
                        dependence_note: dependence_note, extra_school_events_band: extra_school_events_band,
                        report_header_layout: layout)
  end

  def student_row(name)
    { name: name, dependence: false, cells: ['.'], absences: 0 }
  end

  def block(rows)
    { class_numbers: ['1'], days: ['2'], months: ['3'], legend: 'Legenda', rows: rows }
  end

  def rows_by_page(blocks)
    paginator.paginate(blocks).map { |page| page[:rows].size }
  end

  it 'moves to the next page the students whose social names no longer fit above the footer' do
    # 564,09 - 85,08 de cabeçalho - 39,5 de cabeçalho da grade - 31,5 de rodapé = 408,01pt:
    # 18 linhas de 22,5pt
    expect(rows_by_page([block(Array.new(20) { social_name_row })])).to eq([18, 2])
  end

  it 'keeps the limit of students by page when the names fit in one line' do
    expect(rows_by_page([block(Array.new(30) { one_line_row })])).to eq([29, 1])
  end

  it 'measures a registered name wider than the name cell as an extra line' do
    expect(rows_by_page([block(Array.new(14) { three_lines_row })])).to eq([12, 2])
  end

  it 'fits more students on the pages without the report header' do
    pages = paginator.paginate([block(Array.new(40) { social_name_row })])

    expect(pages.map { |page| page[:rows].size }).to eq([18, 21, 1])
  end

  it 'starts every block of columns on a new page and marks only the last page of the report' do
    pages = paginator.paginate([block(Array.new(3) { one_line_row }), block(Array.new(3) { one_line_row })])

    expect(pages.map { |page| page[:rows].size }).to eq([3, 3])
    expect(pages.map { |page| page[:last_page] }).to eq([false, true])
  end

  it 'prints a block without students on a page without rows' do
    pages = paginator.paginate([block([])])

    expect(pages.map { |page| [page[:rows], page[:last_page]] }).to eq([[[], true]])
  end

  it 'reserves the classes given row on the last page' do
    # A última página comporta 29 linhas de 13,25pt com a linha de "Aulas dadas" (394,76pt)
    expect(rows_by_page([block(Array.new(29) { one_line_row })])).to eq([29])
  end

  context 'when the report has the total absences column' do
    let(:show_total_absences) { true }

    it 'measures the names of the last block in the narrower name cell' do
      # Com a coluna de total de faltas a célula do nome fica com 204,39pt úteis: o nome de registro
      # quebra numa terceira linha e as linhas passam de 22,5pt para 31,75pt.
      expect(rows_by_page([block(Array.new(20) { wide_social_name_row })])).to eq([12, 8])
    end

    it 'keeps the wider name cell on the blocks before the last' do
      blocks = [block(Array.new(20) { wide_social_name_row }), block([one_line_row])]

      expect(rows_by_page(blocks)).to eq([18, 2, 1])
    end

    it 'moves the column to the last block with students when the last block has none' do
      pages = paginator.paginate([block(Array.new(20) { wide_social_name_row }), block([])])

      expect(pages.map { |page| page[:rows].size }).to eq([12, 8, 0])
      expect(pages.map { |page| page[:total_absences_column] }).to eq([true, true, false])
    end
  end

  context 'when the report has the frequency percentage column' do
    let(:show_percentage) { true }

    it 'measures the names in the narrower name cell' do
      # O nome de registro quebra numa terceira linha: 12 linhas de 31,75pt na primeira página
      expect(rows_by_page([block(Array.new(20) { social_name_row })])).to eq([12, 8])
    end

    it 'keeps the boundary name in one line when the total absences column is off' do
      expect(rows_by_page([block(Array.new(20) { boundary_name_row })])).to eq([18, 2])
    end
  end

  context 'when the report has the frequency percentage and the total absences columns' do
    let(:show_percentage) { true }
    let(:show_total_absences) { true }

    it 'measures the names of the last block in the narrowest name cell' do
      # As duas colunas automáticas dividem a sobra: 170,62pt úteis, 18pt menos que com o percentual sozinho.
      # O nome de 172,03pt quebra em duas linhas e a linha passa de 22,5pt para 31,75pt.
      expect(rows_by_page([block(Array.new(20) { boundary_name_row })])).to eq([12, 8])
    end
  end

  context 'when the school name breaks in the report header' do
    # 738pt na Helvetica 12pt: três linhas na célula de 343pt, cinco na célula com entidade e órgão
    let(:report_header_texts) do
      [
        'Prefeitura Municipal',
        'Secretaria Municipal de Educação',
        'ESCOLA MUNICIPAL DE ENSINO FUNDAMENTAL PROFESSORA ANA MARIA DOS SANTOS PEREIRA DE ALBUQUERQUE E SILVA'
      ]
    end

    it 'reserves the extra lines of the report header on the first page' do
      # Cinco linhas de 13,5pt mais 4pt de espaçamento passam 15,5pt das quatro linhas de 14pt:
      # 408,01 - 15,5 = 392,51pt, 17 linhas de 22,5pt
      expect(rows_by_page([block(Array.new(40) { social_name_row })])).to eq([17, 21, 2])
    end

    context 'with the school name in two lines' do
      let(:report_header_texts) do
        ['Prefeitura Municipal', 'Secretaria Municipal de Educação',
         'ESCOLA MUNICIPAL DE ENSINO FUNDAMENTAL PROFESSORA ANA MARIA DOS SANTOS']
      end

      it 'grows the report header by what the fourth line exceeds' do
        # 4 x 13,5 + 4 = 58pt, 2pt além das quatro linhas de 14pt. 14 linhas de 22,5pt e 7 de 13,25pt somam
        # 407,75pt: cabem nos 408,01pt sem o crescimento, e nos 406,01pt a última vai para a página seguinte.
        rows = Array.new(14) { social_name_row } + Array.new(12) { one_line_row }

        expect(rows_by_page([block(rows)])).to eq([20, 6])
      end
    end
  end

  context 'when the teacher or the classroom name does not fit the base column in the report header' do
    let(:rows) { [block(Array.new(40) { social_name_row })] }
    let(:report_header_texts) do
      ['Prefeitura Municipal', 'Secretaria Municipal de Educação',
       'ESCOLA MUNICIPAL DE ENSINO FUNDAMENTAL PROFESSORA ANA MARIA']
    end

    it 'keeps the rows of the first page when the names fit in one line' do
      expect(rows_by_page(rows)).to eq([18, 21, 1])
    end

    it 'reserves the second line of the teacher name when the column stays narrower than the name' do
      report_header_values[:teacher_name] = 'ALESSANDRA MENEZES BASTOS DA SILVA'
      report_header_values[:classroom_description] = 'AEE 4º feira - VESP - 1º turma'

      expect(rows_by_page(rows)).to eq([17, 21, 2])
    end

    it 'reserves at most two lines for a name, which is cut after the second line' do
      two_lines = report_header_values.merge(teacher_name: 'ALESSANDRA MENEZES BASTOS DA SILVA')
      six_lines = report_header_values.merge(teacher_name: ('ALESSANDRA MENEZES BASTOS DA SILVA ' * 6).strip)
      rows_by_values = ->(values) { paginator_for(values).paginate(rows).map { |page| page[:rows].size } }

      expect(rows_by_values.call(six_lines)).to eq(rows_by_values.call(two_lines))
    end

    it 'reserves the extra lines when the names need more than the columns can take from the school' do
      report_header_values[:teacher_name] = ('ALESSANDRA MENEZES BASTOS DA SILVA ' * 3).strip

      expect(rows_by_page(rows).first).to be < 18
    end
  end

  context 'when the report header is printed on every page' do
    let(:display_header_on_all_pages) { true }

    it 'reserves the report header height on every page' do
      expect(rows_by_page([block(Array.new(40) { social_name_row })])).to eq([18, 18, 4])
    end
  end

  context 'when the dependence note is printed' do
    let(:dependence_note) { true }

    it 'reserves the dependence note height above the legend on every page' do
      pages = paginator.paginate([block(Array.new(30) { one_line_row })])

      expect(pages.map { |page| page[:rows].size }).to eq([28, 2])
      expect(pages.map { |page| page[:footer_height] }).to eq([55.7, 55.7])
    end
  end

  context 'when the second teacher signature is printed' do
    let(:second_teacher_signature) { true }

    it 'raises the footer by the second signature line' do
      pages = paginator.paginate([block(Array.new(30) { one_line_row })])

      expect(pages.map { |page| page[:rows].size }).to eq([28, 2])
      expect(pages.map { |page| page[:footer_height] }).to eq([55.5, 55.5])
    end
  end

  context 'when the report has extra school events notes' do
    let(:extra_school_events_band) { true }

    it 'reserves the notes band only on the last page' do
      pages = paginator.paginate([block(Array.new(29) { one_line_row })])

      expect(pages.map { |page| page[:rows].size }).to eq([28, 1])
      expect(pages.map { |page| page[:footer_height] }).to eq([31.5, 51.5])
    end
  end

  describe '#footer_height' do
    context 'when the dependence note and the notes band are printed' do
      let(:dependence_note) { true }

      it 'reserves the dependence note above the notes band' do
        expect(paginator.footer_height(extra_school_events_band: true)).to eq(60.7)
      end
    end
  end
end
