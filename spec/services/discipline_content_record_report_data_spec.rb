require 'rails_helper'

RSpec.describe DisciplineContentRecordReportData, type: :service do
  let(:header_on_all_pages) { false }
  let(:show_daily_activities) { true }
  let(:unity) { Unity.new(name: 'Escola Municipal Exemplo') }
  let(:classroom) { Classroom.new(description: '9º ano A', unity: unity) }
  let(:discipline) { Discipline.new(description: 'Língua Portuguesa', knowledge_area: KnowledgeArea.new) }
  let(:teacher) { Teacher.new(name: 'Professora Exemplo') }
  let(:entity_configuration) do
    EntityConfiguration.new(entity_name: 'Prefeitura Exemplo', organ_name: 'Secretaria de Educação')
  end
  let(:records) { [build_record(Date.new(2017, 2, 1), ['Leitura'], 'Roda de conversa')] }
  let(:date_start) { '01/02/2017' }
  let(:date_end) { '28/02/2017' }

  subject(:report) do
    described_class.call(
      entity_configuration: entity_configuration,
      date_start: date_start,
      date_end: date_end,
      discipline_content_records: double('relation', preload: records),
      teacher: teacher
    )
  end

  before do
    allow(GeneralConfiguration).to receive(:current).and_return(
      GeneralConfiguration.new(
        display_header_on_all_reports_pages: header_on_all_pages,
        display_daily_activies_log: show_daily_activities
      )
    )
    allow(Translator).to receive(:t)
      .with('activerecord.attributes.discipline_content_record.contents')
      .and_return('Conteúdos')
  end

  # Registro em memória: o relatório só lê os dados já carregados.
  def build_record(date, contents, activities = nil)
    content_record = ContentRecord.new(record_date: date, daily_activities_record: activities, classroom: classroom)
    contents.each_with_index do |description, index|
      content_record.content_records_contents.build(id: index + 1, content: Content.new(description: description))
    end

    DisciplineContentRecord.new(content_record: content_record, discipline: discipline)
  end

  def page_texts(page)
    page[:texts].map { |text| text[:lines].map { |chunks| chunks.map(&:first).join }.join("\n") }
  end

  def all_texts
    report[:pages].map { |page| page_texts(page) }
  end

  describe 'header and identification' do
    it 'prints the title, entity, organ and the unity of the first record' do
      texts = all_texts.first

      expect(texts).to include('Registros de conteúdos por disciplina - Registros de conteúdo')
      expect(texts).to include("Prefeitura Exemplo\nSecretaria de Educação\nEscola Municipal Exemplo")
    end

    it 'identifies unity, discipline, classroom, the current teacher and the period' do
      texts = all_texts.first

      expect(texts).to include('Unidade', 'Escola Municipal Exemplo', 'Disciplina', 'Língua Portuguesa', 'Turma',
                               '9º ano A', 'Professor', 'Professora Exemplo', 'Período',
                               '01/02/2017 a 28/02/2017')
    end

    context 'when a date of the period is blank' do
      let(:date_end) { '' }

      it 'prints a dash as the period' do
        expect(all_texts.first).to include('-')
        expect(all_texts.first.grep(/ a /)).to eq([])
      end
    end

    context 'when the knowledge area groups the descriptors' do
      let(:discipline) do
        Discipline.new(description: 'Apresenta as tarefas em dia',
                       knowledge_area: KnowledgeArea.new(description: 'Objetivos do 1º ano', group_descriptors: true))
      end

      it 'identifies the knowledge area instead of the discipline' do
        expect(all_texts.first).to include('Objetivos do 1º ano')
        expect(all_texts.first).not_to include('Apresenta as tarefas em dia')
      end
    end

    it 'has no logo when the entity has none' do
      expect(report[:logo_src]).to be_nil
      expect(report[:pages].first[:images]).to eq([])
    end

    context 'when the logo is in a format Prawn does not read' do
      before do
        allow(entity_configuration).to receive(:cached_logo_data)
          .and_return(data: 'GIF89a'.b, content_type: 'image/gif')
      end

      it 'has no logo and does not notify' do
        expect(Honeybadger).not_to receive(:notify)

        expect(report[:logo_src]).to be_nil
        expect(report[:pages].first[:images]).to eq([])
      end
    end

    context 'when the logo file is truncated' do
      let(:png) { File.binread(Rails.root.join('spec/fixtures/image.png')) }

      before do
        allow(entity_configuration).to receive(:cached_logo_data)
          .and_return(data: png[0, 60], content_type: 'image/png')
        allow(Honeybadger).to receive(:notify)
      end

      it 'prints the report without the logo and notifies' do
        expect(report[:pages].first[:images]).to eq([])
        expect(Honeybadger).to have_received(:notify)
      end
    end
  end

  describe 'general information' do
    let(:records) do
      [
        build_record(Date.new(2017, 2, 1), %w[Leitura Escrita Oralidade], 'Roda de conversa'),
        build_record(Date.new(2017, 2, 2), ['Gramática'], nil)
      ]
    end

    it 'prints one row per record with the date, the contents in link order and the activities' do
      texts = all_texts.first

      expect(texts).to include('Data', 'Conteúdos', 'Registro das atividades', '01/02/2017',
                               'Leitura, Escrita, Oralidade', 'Roda de conversa', '02/02/2017', 'Gramática')
    end

    it 'orders the contents by the link, not by the content' do
      record = records.first
      record.content_record.content_records_contents.first.id = 10

      expect(all_texts.first).to include('Escrita, Oralidade, Leitura')
    end

    context 'when the daily activities log is hidden' do
      let(:show_daily_activities) { false }

      it 'has no activities column' do
        expect(all_texts.flatten).not_to include('Registro das atividades', 'Roda de conversa')
      end
    end

    it 'uses the custom translation for the contents column' do
      allow(Translator).to receive(:t)
        .with('activerecord.attributes.discipline_content_record.contents')
        .and_return('Objetos de conhecimento')

      expect(all_texts.first).to include('Objetos de conhecimento')
    end

    it 'prints a question mark for characters outside Windows-1252' do
      records.first.content_record.content_records_contents.first.content.description = "ﬁcção ✓"

      expect(all_texts.first).to include('?cção ?, Escrita, Oralidade')
    end
  end

  describe 'pagination' do
    let(:records) { Array.new(60) { |index| build_record(Date.new(2017, 1, 1) + index, ["Conteúdo #{index}"]) } }

    it 'numbers every page and stamps the emission time' do
      pages = all_texts

      expect(pages.size).to be > 1
      pages.each_with_index do |texts, index|
        expect(texts).to include("Página #{index + 1} de #{pages.size}")
        expect(texts.grep(%r{\AData e hora: \d{2}/\d{2}/\d{4} \d{2}:\d{2}\z}).size).to eq(1)
      end
    end

    it 'prints the report header only on the first page' do
      title = 'Registros de conteúdos por disciplina - Registros de conteúdo'

      expect(all_texts.map { |texts| texts.count(title) }).to eq([1] + [0] * (all_texts.size - 1))
    end

    it 'repeats the column header on every page with records' do
      pages_with_records = all_texts.select { |texts| texts.any? { |text| text.start_with?('Conteúdo ') } }

      expect(pages_with_records.size).to be > 1
      expect(pages_with_records.map { |texts| texts.count('Registro das atividades') }).to all(eq(1))
    end

    # Só as linhas cinza têm fundo desenhado: a primeira logo abaixo do cabeçalho das colunas e
    # as seguintes a cada duas linhas de registro.
    it 'restarts the zebra on every page with a gray first row' do
      gray_tops = report[:pages][1][:rects].map { |rect| rect[:y] }.uniq
      row_height = PrawnTextWrapper.line_height(10) + 10
      head_height = PrawnTextWrapper.line_height(8, :bold) + 6

      # As faixas ficam sobre a grade de pixels: até meio pixel da posição calculada.
      expect(gray_tops.first).to be_within(0.38).of(described_class::MARGIN + head_height)
      expect(gray_tops.each_cons(2).map { |a, b| b - a }).to all(be_within(0.76).of(row_height * 2))
    end

    # Linha de 1px no centro de um pixel da folha em 100% sai com a mesma espessura em todo o
    # relatório; o pixel da largura e o da altura têm tamanhos diferentes.
    it 'draws each grid line once, on the center of a pixel' do
      report[:pages].each { |page| expect(page[:lines]).to eq(page[:lines].uniq) }

      lines = report[:pages].flat_map { |page| page[:lines] }
      xs = lines.flat_map { |x1, _, x2, _| [x1, x2] }
      ys = lines.flat_map { |_, y1, _, y2| [y1, y2] }
      in_center = lambda do |values, pixel|
        values.map { |value| (((value / pixel) - 0.5) - ((value / pixel) - 0.5).round).abs < 0.001 }.uniq
      end

      expect(lines).not_to be_empty
      expect(in_center.call(xs, ReportPixelGrid::PIXEL_WIDTH)).to eq([true])
      expect(in_center.call(ys, ReportPixelGrid::PIXEL_HEIGHT)).to eq([true])
    end

    it 'prints the signatures on the last page' do
      expect(all_texts.last).to include("______________________________________________\nProfessor(a)",
                                        "______________________________________________\nCoordenador(a)/diretor(a)")
    end

    context 'when the header is printed on all pages' do
      let(:header_on_all_pages) { true }

      it 'prints the report header on every page' do
        title = 'Registros de conteúdos por disciplina - Registros de conteúdo'

        expect(all_texts.map { |texts| texts.count(title) }).to all(eq(1))
      end
    end
  end

  describe 'a record taller than the page' do
    let(:records) do
      [
        build_record(Date.new(2017, 2, 1), [Array.new(200) { |index| "linha #{index}" }.join("\n")]),
        build_record(Date.new(2017, 2, 2), ['Gramática'])
      ]
    end

    def contents_lines(page)
      page[:texts].map { |text| text[:lines].map { |chunks| chunks.map(&:first).join } }
                  .select { |lines| lines.first.to_s.start_with?('linha ') }
                  .flatten
    end

    it 'starts right below the column header and continues on the next pages without losing lines' do
      lines = report[:pages].flat_map { |page| contents_lines(page) }

      expect(lines).to eq(Array.new(200) { |index| "linha #{index}" })
      expect(report[:pages].first(3).map { |page| contents_lines(page).empty? }).to eq([false, false, false])
    end

    it 'repeats the column header and prints the date only on the first part' do
      expect(all_texts.map { |texts| texts.count('Data') }).to all(eq(1))
      expect(all_texts.map { |texts| texts.count('01/02/2017') }).to eq([1] + [0] * (all_texts.size - 1))
    end

    it 'keeps the next record after the last part' do
      expect(all_texts.last).to include('02/02/2017', 'Gramática')
    end

    it 'keeps every part of the record inside the page' do
      report[:pages].each do |page|
        bottom = page[:rects].map { |rect| rect[:y] + rect[:height] }.max

        expect(bottom).to be <= described_class::MARGIN + described_class::BOUNDS_HEIGHT
      end
    end
  end

  describe 'a record that does not fit in the space left on the page' do
    let(:records) do
      [build_record(Date.new(2017, 2, 1), [Array.new(60) { |index| "linha #{index}" }.join("\n")])]
    end

    def pages_with(line)
      all_texts.each_index.select { |index| all_texts[index].any? { |text| text.split("\n").include?(line) } }
    end

    it 'starts on the same page and continues on the next one' do
      expect(pages_with('linha 0')).to eq([0])
      expect(pages_with('linha 59')).to eq([1])
      expect(all_texts[1]).to include('Data')
    end

    it 'does not leave a single line for the next page' do
      continued = all_texts[1].find { |text| text.start_with?('linha ') }

      expect(continued.split("\n").size).to be >= 2
    end
  end

  describe 'a report header taller than the page' do
    let(:header_on_all_pages) { true }
    let(:entity_configuration) do
      EntityConfiguration.new(entity_name: 'Prefeitura Exemplo', organ_name: Array.new(60) { 'Secretaria' }.join("\n"))
    end
    let(:records) { [build_record(Date.new(2017, 2, 1), [Array.new(30) { |index| "linha #{index}" }.join("\n")])] }

    it 'raises instead of opening pages without room for the record' do
      expect { Timeout.timeout(10) { report } }.to raise_error(Prawn::Errors::CannotFit)
    end
  end

  describe 'blank lines in the activities' do
    let(:records) do
      [
        build_record(Date.new(2017, 2, 1), ['Leitura'], "#{"\r\n" * 300}Texto depois das linhas em branco\r\n\r\n"),
        build_record(Date.new(2017, 2, 2), ['Gramática'], "Início\n\n\n\nFim")
      ]
    end

    it 'prints a single blank line for each run in a record taller than the page' do
      expect(report[:pages].size).to eq(1)
      expect(all_texts.first).to include("\nTexto depois das linhas em branco\n")
    end

    it 'keeps every blank line of a record that fits in the page' do
      expect(all_texts.flatten).to include("Início\n\n\n\nFim")
    end
  end

  describe 'short records' do
    let(:records) do
      Array.new(40) { |index| build_record(Date.new(2017, 1, 1) + index, ["Primeira #{index}\nSegunda #{index}"]) }
    end

    it 'never splits a record of two lines' do
      40.times do |index|
        page = all_texts.index { |texts| texts.include?("Primeira #{index}\nSegunda #{index}") }

        expect(page).not_to be_nil
      end
    end
  end

  describe 'loading from the database' do
    let(:teacher_discipline_classroom) { create(:teacher_discipline_classroom, :with_classroom_semester_steps) }

    around do |example|
      Entity.find_by(domain: 'test.host').using_connection { example.run }
    end

    before do
      User.current = create(:user, admin: true)
    end

    it 'reads the records, contents and names without a query per record' do
      content_record = create(
        :content_record,
        :with_contents,
        contents_count: 2,
        teacher: teacher_discipline_classroom.teacher,
        classroom_id: teacher_discipline_classroom.classroom_id
      )
      content_record.not_validate_columns = true
      create(:discipline_content_record, content_record: content_record,
                                         discipline_id: teacher_discipline_classroom.discipline_id,
                                         teacher_id: teacher_discipline_classroom.teacher_id)
      relation = DisciplineContentRecord.where(content_record_id: content_record.id).order_by_content_record_date
      expected = content_record.content_records_contents.order(:id).map { |link| link.content.description }.join(', ')

      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
      data = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        described_class.call(entity_configuration: entity_configuration, date_start: date_start, date_end: date_end,
                             discipline_content_records: relation, teacher: teacher)
      end

      expect(page_texts(data[:pages].first)).to include(expected, teacher_discipline_classroom.classroom.description)
      # Uma consulta dos registros e uma por associação carregada: disciplina, área de conhecimento,
      # registro de conteúdo, turma, unidade, vínculos com os conteúdos e conteúdos.
      expect(queries).to eq(8)
    end
  end
end
