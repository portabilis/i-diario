require 'rails_helper'

RSpec.describe AttendanceRecordReportPaginator, type: :service do
  subject(:paginator) do
    described_class.new(
      display_header_on_all_pages: display_header_on_all_pages,
      show_percentage: show_percentage,
      second_teacher_signature: second_teacher_signature,
      dependence_note: dependence_note,
      extra_school_events_band: extra_school_events_band,
      report_header_texts: report_header_texts,
      report_header_values: report_header_values
    )
  end

  let(:display_header_on_all_pages) { false }
  let(:show_percentage) { false }
  let(:second_teacher_signature) { false }
  let(:dependence_note) { false }
  let(:extra_school_events_band) { false }
  let(:report_header_texts) { ['Prefeitura Municipal', 'Secretaria Municipal de Educação', 'Escola Municipal'] }
  let(:report_header_values) { { classroom: '6º Ano D', discipline: 'Arte', teacher: 'MARIA DA SILVA' } }

  let(:one_line_row) { student_row('Aluno de teste com nome curto') }
  # O nome social ocupa duas linhas: o nome social e o nome de registro, que tem 202pt de largura
  # e cabe na célula do nome só quando o relatório não tem a coluna de percentual.
  let(:social_name_row) { student_row("CAROL \n Nome de registro: CAROLINA FONSECA DE ANDRADE") }
  # O nome de registro passa da largura da célula sem a coluna de percentual e quebra numa terceira linha.
  let(:three_lines_row) { student_row("QUIM \n Nome de registro: JOAQUIM PEREIRA DE ALBUQUERQUE NETO") }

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

  context 'when the report has the frequency percentage column' do
    let(:show_percentage) { true }

    it 'measures the names in the narrower name cell' do
      # O nome de registro quebra numa terceira linha: 12 linhas de 31,75pt na primeira página
      expect(rows_by_page([block(Array.new(20) { social_name_row })])).to eq([12, 8])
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

  context 'when the teacher or the classroom name breaks in the report header' do
    let(:rows) { [block(Array.new(40) { social_name_row })] }
    # Escola de nome largo: a coluna da entidade fica no máximo e o professor na largura-base
    let(:report_header_texts) do
      ['Prefeitura Municipal', 'Secretaria Municipal de Educação', 'ESCOLA MUNICIPAL DE ENSINO FUNDAMENTAL PROFESSORA ANA MARIA']
    end

    it 'reserves one extra line when the teacher name takes two lines' do
      # 34 caracteres a 10pt passam dos 193,5pt úteis da célula de 200pt
      report_header_values[:teacher] = 'ALESSANDRA MENEZES BASTOS DA SILVA'

      expect(rows_by_page(rows)).to eq([17, 21, 2])
    end

    it 'reserves the lines of the classroom and of the teacher together' do
      # Turma e professor em duas linhas cada: 22pt a mais, 17 linhas de 22,5pt
      report_header_values[:classroom] = 'AEE 4º feira - VESP - 1º turma'
      report_header_values[:teacher] = 'ALESSANDRA MENEZES BASTOS DA SILVA'

      expect(rows_by_page(rows)).to eq([17, 21, 2])
    end

    context 'with a short school name' do
      let(:report_header_texts) { ['Prefeitura Municipal', 'Secretaria Municipal de Educação', 'Escola Municipal'] }

      it 'keeps the teacher name in one line in the wider teacher column' do
        report_header_values[:teacher] = 'ALESSANDRA MENEZES BASTOS DA SILVA'

        expect(rows_by_page(rows)).to eq([18, 21, 1])
      end
    end

    it 'keeps the rows of the first page when the names fit in one line' do
      expect(rows_by_page(rows)).to eq([18, 21, 1])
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
