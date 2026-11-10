require 'rails_helper'

RSpec.describe AttendanceRecordReportPaginator, type: :service do
  subject(:paginator) do
    described_class.new(
      display_header_on_all_pages: display_header_on_all_pages,
      show_percentage: show_percentage,
      second_teacher_signature: second_teacher_signature,
      dependence_note: dependence_note,
      extra_school_events_band: extra_school_events_band
    )
  end

  let(:display_header_on_all_pages) { false }
  let(:show_percentage) { false }
  let(:second_teacher_signature) { false }
  let(:dependence_note) { false }
  let(:extra_school_events_band) { false }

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
