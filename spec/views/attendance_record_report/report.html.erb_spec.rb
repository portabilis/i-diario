require 'rails_helper'

# Renderiza a view a partir do hash no formato entregue pelo AttendanceRecordReportData, sem banco.
RSpec.describe 'attendance_record_report/report', type: :view do
  let(:grid_page) do
    {
      show_grid: true,
      show_total_absences: false,
      class_numbers: %w[1 2],
      days: %w[1 2],
      months: %w[2 2],
      rows: [
        { sequence_label: '1', name: 'Ana', dependence: false, cells: %w[. F], absences: 1, total_absences: 3,
          frequency_percentage: '50%' }
      ],
      legend: 'Legenda: N - Não enturmado',
      show_classes_given: true,
      extra_school_events_text: 'Passeio: 02/02/2017',
      events_page_text: nil,
      footer_height: 51.5,
      show_report_header: true,
      number: 'Página 1 de 2'
    }
  end
  let(:events_page) do
    {
      show_grid: false,
      show_total_absences: false,
      class_numbers: [],
      days: [],
      months: [],
      rows: [],
      legend: nil,
      show_classes_given: false,
      extra_school_events_text: nil,
      events_page_text: 'Feira: 10/02/2017',
      footer_height: 31.5,
      show_report_header: false,
      number: 'Página 2 de 2'
    }
  end
  let(:report_data) do
    {
      header: {
        logo_data_uri: nil, entity_name: 'Rede', organ_name: 'Secretaria', unity_name: 'Escola',
        classroom_description: '5º ano', year: '2017', period: 'De 01/02/2017 a 28/02/2017',
        discipline: 'Matemática', teacher_name: 'Professora',
        column_widths: [70.0, 343.55, 50.0, 50.0, 100.0, 200.0]
      },
      show_percentage: true,
      second_teacher_signature: false,
      any_student_with_dependence: false,
      columns_count: 45,
      classes_given: 2,
      pages: [grid_page, events_page]
    }
  end

  before do
    assign(:report_data, report_data)
    render template: 'attendance_record_report/report'
  end

  it 'prints the report header only on the pages marked for it and the grid only on pages with students' do
    expect(rendered.scan('class="report-header"').size).to eq(1)
    expect(rendered.scan('class="grid"').size).to eq(1)
    expect(rendered.scan('class="legend"').size).to eq(1)
  end

  # O paginador reserva no máximo duas linhas para turma, disciplina e professor nas larguras de `column_widths`:
  # a view precisa desenhar essas larguras e cortar o texto depois da segunda linha.
  it 'draws the report header columns with the given widths and clips the names after two lines' do
    expect(rendered.scan(/<col style="width: ([\d.]+)pt">/).flatten).to eq(%w[70.0 343.55 50.0 50.0 100.0 200.0])
    expect(rendered).to include('<div class="value-text">5º ano</div>')
    expect(rendered).to include('<div class="value-text">Matemática</div>')
    expect(rendered).to include('<div class="value-text">Professora</div>')
    expect(rendered).to match(/\.report-header \.value-text \{\s*max-height: 22pt;\s*overflow: hidden;/)
  end

  it 'reserves the footer band of each page below the grid' do
    expect(rendered.scan(/<div class="page" style="padding-bottom: ([\d.]+)pt">/).flatten).to eq(%w[51.5 31.5])
  end

  context 'when the entity has a logo and the report header is printed on every page' do
    let(:logo_data_uri) { 'data:image/png;base64,iVBORw0KGgo=' }
    let(:events_page) { super().merge(show_report_header: true) }
    let(:report_data) { super().deep_merge(header: { logo_data_uri: logo_data_uri }) }

    it 'declares the logo once in the stylesheet and references it on every page' do
      expect(rendered.scan(logo_data_uri).size).to eq(1)
      expect(rendered.scan('<div class="logo-image"></div>').size).to eq(2)
      expect(rendered).not_to include('<img')
    end
  end

  it 'prints the student row with its cells, absences, frequency percentage and the classes given' do
    expect(rendered).to include('Ana')
    expect(rendered).to include('<td>.</td><td>F</td>')
    expect(rendered).to include('50%')
    expect(rendered).to include('Aulas dadas: 2')
  end

  it 'does not print the total absences column on the pages before the last block' do
    expect(rendered).not_to include('Total de<br>faltas')
    expect(rendered).not_to include('<col class="total-absences-column">')
  end

  context 'when the page prints the total absences column' do
    let(:grid_page) { super().merge(show_total_absences: true) }
    let(:report_data) { super().merge(columns_count: 46) }

    it 'prints the total absences header and the total of each student' do
      expect(rendered).to include('Total de<br>faltas')
      expect(rendered).to include('<col class="total-absences-column">')
    end

    it 'prints the absences, the frequency percentage and the total in this order' do
      expect(rendered).to match(
        %r{<td class="fixed-column">1</td>\s*<td class="fixed-column">50%</td>\s*<td class="fixed-column">3</td>}
      )
      expect(rendered).to include('colspan="46"')
    end
  end

  it 'prints the notes in the band and on their own page, with the page numbers' do
    expect(rendered).to include('<div class="extra-school-events">Passeio: 02/02/2017</div>')
    expect(rendered).to include('<div class="extra-school-events-page">Feira: 10/02/2017</div>')
    expect(rendered.scan(/Página \d de 2/)).to eq(['Página 1 de 2', 'Página 2 de 2'])
  end

  context 'when a student has a social name and the report has students taking dependence' do
    let(:grid_page) do
      super().merge(
        rows: [
          { sequence_label: '1', name: "Aninha \n Nome de registro: Ana", social_name: 'Aninha', dependence: true,
            cells: %w[. F], absences: 1, frequency_percentage: '50%' },
          { sequence_label: '2', name: 'Bruno', social_name: nil, dependence: false,
            cells: %w[. .], absences: 0, frequency_percentage: nil }
        ]
      )
    end
    let(:report_data) { super().merge(any_student_with_dependence: true) }

    it 'breaks the social name cell before the registered name' do
      expect(rendered).to include('<td class="student-name" colspan="2">* Aninha<br />Nome de registro: Ana</td>')
      expect(rendered).to include('<td class="student-name" colspan="2">Bruno</td>')
    end

    it 'prints the dependence note above the notes band only on the page that has the band' do
      expect(rendered.scan(/class="dependence-note[^"]*"/)).to eq(
        ['class="dependence-note above-extra-school-events"', 'class="dependence-note"']
      )
    end
  end
end
