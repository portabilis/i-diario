require 'rails_helper'

# Renderiza a view a partir do hash no formato entregue pelo ExamRecordReportData, sem banco.
RSpec.describe 'exam_record_report/report', type: :view do
  let(:first_page) do
    {
      exam_headers: [
        { title: 'Prova 1', details: ['05/03', '10.0'] },
        { title: 'Rec. Prova 1', details: ['12/03'] }
      ],
      empty_headers_count: 8,
      rows: [
        { sequence: '1', name_lines: ['Ana'], scores: ['9,5', '10,0'], empty_scores_count: 8,
          recovery_lowest_note: '', average: '9,8', filler: false },
        { sequence: '2', name_lines: [], scores: [], empty_scores_count: 10,
          recovery_lowest_note: '', average: '', filler: true }
      ],
      show_report_header: true,
      number: 'Página 1 de 2'
    }
  end
  let(:second_page) do
    first_page.merge(show_report_header: false, number: 'Página 2 de 2')
  end
  let(:report_data) do
    {
      header: {
        logo_data_uri: nil, entity_name: 'Rede', organ_name: 'Secretaria', unity_name: 'Escola',
        classroom_description: '5º ano', year: '2017', step: '1º Bimestre', discipline: 'Matemática',
        teacher_name: 'Professora'
      },
      show_recovery_lowest_note: false,
      legend: 'Legendas: N - Não enturmado',
      any_student_with_dependence: false,
      pages: [first_page, second_page]
    }
  end

  before do
    assign(:report_data, report_data)
    render template: 'exam_record_report/report'
  end

  it 'prints the report header only on the pages marked for it and the grid on every page' do
    expect(rendered.scan('class="report-header"').size).to eq(1)
    expect(rendered.scan('class="grid"').size).to eq(2)
    expect(rendered.scan(/Página \d de 2/)).to eq(['Página 1 de 2', 'Página 2 de 2'])
  end

  it 'prints each column header with its details as separate lines and fills the block with empty headers' do
    expect(rendered).to include(
      '<th><span class="exam-title">Prova 1</span><span class="small">05/03</span><span class="small">10.0</span></th>'
    )
    expect(rendered).to include('<th><span class="exam-title">Rec. Prova 1</span><span class="small">12/03</span></th>')
    expect(rendered.scan('<th></th>').size).to eq(16)
  end

  it 'prints the student row with its scores, the empty cells and the average, without the lowest note column' do
    expect(rendered).to include('<td class="student-name">Ana</td><td>9,5</td><td>10,0</td>')
    expect(rendered).to include('<td class="average">9,8</td>')
    expect(rendered).not_to include('Rec. geral')
  end

  it 'marks the filler rows that complete the table' do
    expect(rendered.scan('class="student-row filler-row"').size).to eq(2)
    expect(rendered).to include('<td>2</td>')
  end

  it 'prints the legend without the dependence note' do
    expect(rendered.scan('<div class="legend">Legendas: N - Não enturmado</div>').size).to eq(2)
    expect(rendered).not_to include('<div class="dependence-note">')
    expect(rendered.scan('<div class="page">').size).to eq(2)
  end

  it 'leaves the logo cell empty when the entity has no logo' do
    expect(rendered).not_to include('class="logo-image"')
    expect(rendered).not_to include('background-image')
  end

  context 'when the entity has a logo and the report header is printed on every page' do
    let(:logo_data_uri) { 'data:image/png;base64,iVBORw0KGgo=' }
    let(:second_page) { first_page.merge(number: 'Página 2 de 2') }
    let(:report_data) { super().deep_merge(header: { logo_data_uri: logo_data_uri }) }

    it 'declares the logo once in the stylesheet and references it on every page' do
      expect(rendered.scan(logo_data_uri).size).to eq(1)
      expect(rendered).to include(%(background-image: url("#{logo_data_uri}")))
      expect(rendered.scan('<div class="logo-image"></div>').size).to eq(2)
      expect(rendered).not_to include('<img')
    end
  end

  context 'when the report has the lowest note recovery, a social name and a student in dependence' do
    let(:first_page) do
      super().merge(
        rows: [
          { sequence: '1', name_lines: ['* Aninha', 'Nome de registro: Ana'], scores: ['9,5', 'DP'],
            empty_scores_count: 8, recovery_lowest_note: '7,0', average: '9,8', filler: false }
        ]
      )
    end
    let(:report_data) { super().merge(show_recovery_lowest_note: true, any_student_with_dependence: true) }

    it 'breaks the social name cell before the registered name' do
      expect(rendered).to include('<td class="student-name">* Aninha<br>Nome de registro: Ana</td>')
    end

    it 'prints the lowest note column after the scores and before the empty cells' do
      expect(rendered).to include('<th>Rec. geral</th>')
      expect(rendered).to match(%r{<td>9,5</td><td>DP</td>\s*<td>7,0</td>\s*<td></td>})
    end

    it 'prints the dependence note on every page, with the footer band that holds it' do
      expect(rendered.scan('<div class="dependence-note">* Alunos cursando dependência</div>').size).to eq(2)
      expect(rendered.scan('<div class="page with-dependence-note">').size).to eq(2)
    end
  end
end
