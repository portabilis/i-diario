require 'rails_helper'

RSpec.describe ExamRecordReportPaginator, type: :service do
  subject(:paginator) do
    described_class.new(
      display_header_on_all_pages: display_header_on_all_pages,
      show_recovery_lowest_note: show_recovery_lowest_note,
      dependence_note: dependence_note
    )
  end

  let(:display_header_on_all_pages) { false }
  let(:show_recovery_lowest_note) { false }
  let(:dependence_note) { false }

  # Título que ocupa as 8 linhas permitidas no cabeçalho de coluna.
  let(:eight_lines_title) do
    ColumnTitleTruncator.new(width: 51.8, max_lines: 8).truncate(
      'Coleta Seletiva: Atividade de Raciocínio Computacional - Organizar informações, seguir ' \
        'sequências de ações e resolver problemas de forma lógica.'
    )
  end
  let(:exam_headers) { [{ title: eight_lines_title, details: ['04/04', '10.0'] }] }

  let(:one_line_row) { student_row('Aluno de teste com nome curto') }
  # O nome social ocupa duas linhas: o nome social e o nome de registro, que tem 202pt de largura
  # e cabe na coluna do nome só quando o relatório não tem a coluna "Rec. geral".
  let(:social_name_row) { student_row('CAROL', 'Nome de registro: CAROLINA FONSECA DE ANDRADE') }
  # O nome de registro passa da largura da coluna e quebra numa terceira linha.
  let(:three_lines_row) { student_row('QUIM', 'Nome de registro: JOAQUIM PEREIRA DE ALBUQUERQUE NETO') }

  def student_row(*name_lines)
    { sequence: '1', name_lines: name_lines, scores: ['8,0'], empty_scores_count: 9,
      recovery_lowest_note: '', average: '8.0', filler: false }
  end

  def block(rows, headers = exam_headers)
    { exam_headers: headers, empty_headers_count: 10 - headers.size, rows: rows }
  end

  def rows_by_page(blocks)
    paginator.paginate(blocks).map { |page| page[:rows].size }
  end

  it 'moves to the next page the students whose social names no longer fit above the footer' do
    # 572,29 - 31 de rodapé - 85,8 de cabeçalho - 97,33 de cabeçalho de coluna = 358,16pt:
    # 15 linhas de 22,5pt
    expect(rows_by_page([block(Array.new(20) { social_name_row })])).to eq([15, 5])
  end

  it 'fits more students on the pages without the report header' do
    pages = paginator.paginate([block(Array.new(40) { social_name_row })])

    expect(pages.map { |page| page[:rows].size }).to eq([15, 19, 6])
    expect(pages.map { |page| page[:show_report_header] }).to eq([true, false, false])
  end

  it 'measures a registered name wider than the column as an extra line' do
    expect(rows_by_page([block(Array.new(12) { three_lines_row })])).to eq([11, 1])
  end

  it 'gives the page more room when the column titles are short' do
    short_title_headers = [{ title: 'Prova', details: ['04/04', '10.0'] }]

    # O cabeçalho de coluna mede 30,69pt, e sobram 424,8pt: 18 linhas de 22,5pt
    expect(rows_by_page([block(Array.new(20) { social_name_row }, short_title_headers)])).to eq([18, 2])
  end

  it 'starts every block of columns on a new page' do
    pages = paginator.paginate([block(Array.new(3) { one_line_row }), block(Array.new(3) { one_line_row })])

    expect(pages.map { |page| page[:rows].size }).to eq([3, 3])
    expect(pages.map { |page| page[:show_report_header] }).to eq([true, false])
  end

  it 'keeps the columns of the block on each of its pages' do
    pages = paginator.paginate([block(Array.new(20) { social_name_row })])

    expect(pages.map { |page| page[:exam_headers] }).to all(eq(exam_headers))
    expect(pages.map { |page| page[:empty_headers_count] }).to all(eq(9))
  end

  context 'when the report header is printed on every page' do
    let(:display_header_on_all_pages) { true }

    it 'reserves the report header height on every page' do
      pages = paginator.paginate([block(Array.new(40) { social_name_row })])

      expect(pages.map { |page| page[:rows].size }).to eq([15, 15, 10])
      expect(pages.map { |page| page[:show_report_header] }).to all(eq(true))
    end
  end

  context 'when the dependence note is printed' do
    let(:dependence_note) { true }

    it 'keeps 25 one-line students on a page with the longest title and the report header' do
      expect(rows_by_page([block(Array.new(26) { one_line_row })])).to eq([25, 1])
    end

    it 'reserves the dependence note height above the legend' do
      expect(rows_by_page([block(Array.new(12) { three_lines_row })])).to eq([10, 2])
    end
  end

  context 'when the report has the lowest note recovery column' do
    let(:show_recovery_lowest_note) { true }

    it 'measures the names in the narrower name column' do
      # O nome de registro quebra numa terceira linha: 11 linhas de 31,75pt na primeira página
      expect(rows_by_page([block(Array.new(20) { social_name_row })])).to eq([11, 9])
    end
  end
end
