require 'rails_helper'

# Renderiza a view a partir do hash no formato entregue pelo AttendanceRecordReportData, sem banco.
RSpec.describe 'attendance_record_report/report', type: :view do
  let(:grid_page) do
    {
      show_grid: true,
      class_numbers: %w[1 2],
      days: %w[1 2],
      months: %w[2 2],
      rows: [
        { sequence_label: '1', name: 'Ana', dependence: false, cells: %w[. F], absences: 1,
          frequency_percentage: '50%' }
      ],
      legend: 'Legenda: N - Não enturmado',
      show_classes_given: true,
      extra_school_events_text: 'Passeio: 02/02/2017',
      events_page_text: nil,
      show_report_header: true,
      number: 'Página 1 de 2'
    }
  end
  let(:events_page) do
    {
      show_grid: false,
      class_numbers: [],
      days: [],
      months: [],
      rows: [],
      legend: nil,
      show_classes_given: false,
      extra_school_events_text: nil,
      events_page_text: 'Feira: 10/02/2017',
      show_report_header: false,
      number: 'Página 2 de 2'
    }
  end
  let(:report_data) do
    {
      header: {
        logo_data_uri: nil, entity_name: 'Rede', organ_name: 'Secretaria', unity_name: 'Escola',
        classroom_description: '5º ano', year: '2017', period: 'De 01/02/2017 a 28/02/2017',
        discipline: 'Matemática', teacher_name: 'Professora'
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

  it 'prints the student row with its cells, absences, frequency percentage and the classes given' do
    expect(rendered).to include('Ana')
    expect(rendered).to include('<td>.</td><td>F</td>')
    expect(rendered).to include('50%')
    expect(rendered).to include('Aulas dadas: 2')
  end

  it 'prints the notes in the band and on their own page, with the page numbers' do
    expect(rendered).to include('<div class="extra-school-events">Passeio: 02/02/2017</div>')
    expect(rendered).to include('<div class="extra-school-events-page">Feira: 10/02/2017</div>')
    expect(rendered.scan(/Página \d de 2/)).to eq(['Página 1 de 2', 'Página 2 de 2'])
  end
end
