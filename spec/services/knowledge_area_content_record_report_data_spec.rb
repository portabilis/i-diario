require 'rails_helper'

RSpec.describe KnowledgeAreaContentRecordReportData, type: :service do
  let(:header_on_all_pages) { false }
  let(:show_daily_activities) { false }
  let(:display_daily_activities_log) { false }
  let(:unity) { Unity.new(name: 'Escola Municipal Exemplo') }
  let(:classroom) { Classroom.new(description: '9º ano A', unity: unity) }
  let(:teacher) { Teacher.new(name: 'Professora Exemplo') }
  let(:entity_configuration) do
    EntityConfiguration.new(entity_name: 'Prefeitura Exemplo', organ_name: 'Secretaria de Educação')
  end
  let(:records) { [build_record(Date.new(2017, 2, 1), ['Leitura'])] }
  let(:date_start) { '01/02/2017' }
  let(:date_end) { '28/02/2017' }

  subject(:report) do
    described_class.call(
      entity_configuration: entity_configuration,
      date_start: date_start,
      date_end: date_end,
      knowledge_area_content_records: double('relation', preload: records),
      teacher: teacher
    )
  end

  before do
    allow(GeneralConfiguration).to receive(:current).and_return(
      GeneralConfiguration.new(
        display_header_on_all_reports_pages: header_on_all_pages,
        display_daily_activies_log: display_daily_activities_log,
        show_daily_activities_in_knowledge_area_content_record_report: show_daily_activities
      )
    )
    allow(Translator).to receive(:t).and_call_original
    allow(Translator).to receive(:t)
      .with('activerecord.attributes.knowledge_area_content_record.contents')
      .and_return('Conteúdos')
  end

  # Registro em memória: o relatório só lê os dados já carregados. Cada conteúdo é a descrição, na
  # ordem do vínculo, e cada área de conhecimento é [id, descrição].
  def build_record(date, contents, activities = nil, areas = [[1, 'Linguagens']])
    content_record = ContentRecord.new(record_date: date, daily_activities_record: activities, classroom: classroom)
    contents.each_with_index do |description, index|
      content_record.content_records_contents.build(id: index + 1, content: Content.new(description: description))
    end

    record = KnowledgeAreaContentRecord.new(content_record: content_record)
    areas.each { |id, description| record.knowledge_areas.build(id: id, description: description) }
    record
  end

  def page_texts(page)
    page[:texts].map { |text| text[:lines].map { |chunks| chunks.map(&:first).join }.join("\n") }
  end

  def all_texts
    report[:pages].map { |page| page_texts(page) }
  end

  def text_x(label)
    report[:pages].first[:texts].find { |text| text[:lines].map { |chunks| chunks.map(&:first).join } == [label] }[:x]
  end

  # Larguras que o prawn-table dá à tabela de informações gerais: as células das linhas fixam 80pt
  # na data e 150pt nas áreas, e o cabeçalho não fixa nada.
  def prawn_column_widths(rows, labels)
    document = Prawn::Document.new(page_size: 'A4', margin: described_class::MARGIN)
    head = labels.map do |label|
      document.make_cell(content: label, size: 8, font_style: :bold, padding: [2, 2, 4, 4])
    end
    body = rows.map do |texts|
      texts.each_with_index.map do |text, index|
        options = { content: text, size: 10 }
        options[:width] = [80, 150][index] if index < 2
        document.make_cell(options)
      end
    end

    document.make_table([head] + body, width: document.bounds.width).column_widths
  end

  it 'prints the title of the content records report' do
    expect(all_texts.first).to include('Registros de conteúdos por áreas de conhecimento - Registros de conteúdo')
  end

  it 'identifies the unity and the classroom of the first record, the current teacher and the period' do
    texts = all_texts.first

    expect(texts).to include("Prefeitura Exemplo\nSecretaria de Educação\nEscola Municipal Exemplo")
    expect(texts).to include('Unidade', 'Escola Municipal Exemplo', 'Turma', '9º ano A', 'Professor',
                             'Professora Exemplo', 'Período', '01/02/2017 a 28/02/2017')
  end

  it 'lays the identification out with the unity fixed at 240pt as the prawn table does' do
    document = Prawn::Document.new(page_size: 'A4', margin: described_class::MARGIN)
    cell = ->(text, **options) { document.make_cell({ content: text, size: 10, padding: [0, 2, 4, 4] }.merge(options)) }
    head = ->(text) { document.make_cell(content: text, size: 8, font_style: :bold, padding: [2, 2, 4, 4]) }
    widths = document.make_table(
      [[head.call('Unidade'), head.call('Turma')],
       [cell.call('Escola Municipal Exemplo', width: 240), cell.call('9º ano A')],
       [head.call('Professor'), head.call('Período')],
       [cell.call('Professora Exemplo'), cell.call('01/02/2017 a 28/02/2017')]],
      width: document.bounds.width
    ).column_widths

    expect(text_x('Turma')).to be_within(0.001).of(described_class::MARGIN + 4 + widths.first)
    expect(text_x('Período')).to be_within(0.001).of(described_class::MARGIN + 4 + widths.first)
  end

  describe 'general information' do
    let(:records) do
      [
        build_record(Date.new(2017, 2, 1), ['Leitura', 'Escrita'], nil, [[1, 'Linguagens']]),
        build_record(Date.new(2017, 2, 2), ['Frações'], nil, [[2, 'Matemática']])
      ]
    end

    it 'prints one row per record with the date, the areas and the contents joined by comma' do
      texts = all_texts.first

      expect(texts).to include('Data', 'Áreas de conhecimento', 'Conteúdos', '01/02/2017', 'Leitura, Escrita',
                               '02/02/2017', 'Frações', 'Matemática')
      expect(texts.count('Linguagens')).to eq(1)
    end

    it 'uses the custom translation of the content record contents for the contents column' do
      allow(Translator).to receive(:t)
        .with('activerecord.attributes.knowledge_area_content_record.contents').and_return('Propostas Temáticas')

      expect(all_texts.first).to include('Propostas Temáticas')
      expect(all_texts.first).to_not include('Conteúdos')
    end

    it 'does not print the daily activities column when the configuration does not show it' do
      expect(all_texts.first).to_not include('Registro das atividades')
    end
  end

  describe 'daily activities' do
    let(:show_daily_activities) { true }
    let(:records) do
      [
        build_record(Date.new(2017, 2, 1), ['Leitura'], 'Roda de conversa'),
        build_record(Date.new(2017, 2, 2), ['Escrita'], nil)
      ]
    end

    it 'prints the column with the activities of each record, blank when there are none' do
      texts = all_texts.first

      expect(texts).to include('Registro das atividades', 'Roda de conversa')
      expect(texts.count('Registro das atividades')).to eq(1)
    end

    it 'does not fix a width for the activities column' do
      widths = prawn_column_widths([['01/02/2017', 'Linguagens', 'Leitura', 'Roda de conversa']],
                                   ['Data', 'Áreas de conhecimento', 'Conteúdos', 'Registro das atividades'])
      left = described_class::MARGIN + 4

      expect(text_x('Registro das atividades')).to be_within(0.001).of(left + widths.first(3).sum)
    end
  end

  describe 'the configuration of the discipline report' do
    let(:display_daily_activities_log) { true }

    it 'does not show the activities column: this report has its own configuration' do
      expect(all_texts.first).to_not include('Registro das atividades')
    end
  end

  describe 'knowledge areas of a record' do
    let(:records) do
      [build_record(Date.new(2017, 2, 1), ['Leitura'], nil, [[3, 'Ciências'], [1, 'Linguagens'], [2, 'Matemática']])]
    end

    it 'lists them by registration order, not in the order they are read' do
      expect(all_texts.first).to include('Linguagens, Matemática, Ciências')
    end
  end

  describe 'a record without contents' do
    let(:records) do
      [build_record(Date.new(2017, 2, 1), []), build_record(Date.new(2017, 2, 2), ['Escrita'])]
    end

    it 'still prints its row, with the contents cell empty' do
      expect(all_texts.first).to include('01/02/2017', '02/02/2017', 'Escrita')
    end
  end

  describe 'contents order' do
    let(:records) do
      record = build_record(Date.new(2017, 2, 1), [])
      record.content_record.content_records_contents.build(id: 9, content: Content.new(description: 'Terceiro'))
      record.content_record.content_records_contents.build(id: 4, content: Content.new(description: 'Primeiro'))
      record.content_record.content_records_contents.build(id: 7, content: Content.new(description: 'Segundo'))
      [record]
    end

    it 'follows the order the contents were linked to the record' do
      expect(all_texts.first).to include('Primeiro, Segundo, Terceiro')
    end
  end

  describe 'column widths' do
    context 'when the contents fill the page width' do
      let(:records) { [build_record(Date.new(2017, 2, 1), ['Conteúdo longo ' * 60])] }

      it 'keeps the columns as narrow as the prawn table' do
        widths = prawn_column_widths([['01/02/2017', 'Linguagens', ('Conteúdo longo ' * 60).strip]],
                                     ['Data', 'Áreas de conhecimento', 'Conteúdos'])
        left = described_class::MARGIN + 4

        expect(widths.first(2)).to eq([80, 150])
        expect(text_x('Áreas de conhecimento')).to be_within(0.001).of(left + widths[0])
        expect(text_x('Conteúdos')).to be_within(0.001).of(left + widths[0] + widths[1])
      end
    end

    context 'when the contents are short' do
      it 'widens the columns as the prawn table does' do
        widths = prawn_column_widths([%w[01/02/2017 Linguagens Leitura]],
                                     ['Data', 'Áreas de conhecimento', 'Conteúdos'])

        expect(widths.first).to be > 80
        expect(text_x('Conteúdos')).to be_within(0.001).of(described_class::MARGIN + 4 + widths.first(2).sum)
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

    it 'continues on the next pages without losing lines' do
      expect(report[:pages].flat_map { |page| contents_lines(page) }).to eq(Array.new(200) { |index| "linha #{index}" })
    end

    it 'prints the date only on the first part and the column titles on every page' do
      expect(all_texts.map { |texts| texts.count('01/02/2017') }).to eq([1] + [0] * (all_texts.size - 1))
      expect(all_texts.map { |texts| texts.count('Data') }).to all(eq(1))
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

    # Cada registro tem a própria data, em dia útil: o professor não repete a área no mesmo dia e o
    # calendário letivo só aceita dias de aula.
    def create_record(contents_count, areas_count: 2)
      @last_record_date = previous_school_day(@last_record_date || Date.current)
      content_record = create(
        :content_record,
        :with_contents,
        contents_count: contents_count,
        record_date: @last_record_date,
        teacher: teacher_discipline_classroom.teacher,
        classroom_id: teacher_discipline_classroom.classroom_id
      )
      content_record.not_validate_columns = true
      area = teacher_discipline_classroom.discipline.knowledge_area
      record = create(:knowledge_area_content_record, content_record: content_record, knowledge_areas: [area],
                                                      teacher_id: teacher_discipline_classroom.teacher_id)
      # A validação exige que as áreas sejam do professor; o vínculo com as outras é criado direto.
      (areas_count - 1).times { record.knowledge_areas << create(:knowledge_area) }
      record
    end

    def previous_school_day(date)
      date -= 1.day
      date -= 1.day until date.on_weekday?
      date
    end

    def queries_for(relation)
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
      data = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        described_class.call(entity_configuration: entity_configuration, date_start: date_start, date_end: date_end,
                             knowledge_area_content_records: relation, teacher: teacher)
      end

      [data, queries]
    end

    it 'reads the records, areas and contents without a query per record' do
      create_record(2)
      single_record_queries = queries_for(KnowledgeAreaContentRecord.order_by_content_record_date).last

      create_record(3)
      create_record(1)
      data, queries = queries_for(KnowledgeAreaContentRecord.order_by_content_record_date)

      texts = page_texts(data[:pages].first)
      expect(texts.grep(%r{\A\d\d/\d\d/\d{4}\z}).size).to eq(3)
      expect(texts).to include(teacher_discipline_classroom.classroom.description)
      # Uma consulta dos registros e uma por associação carregada: vínculos com as áreas, áreas,
      # registro de conteúdo, turma, unidade, vínculos com os conteúdos e conteúdos.
      expect(queries).to eq(8)
      expect(queries).to eq(single_record_queries)
    end

    it 'leaves out the discarded knowledge area still linked to the record' do
      record = create_record(1, areas_count: 1)
      discarded_area = create(:knowledge_area, description: 'Descartada')
      record.knowledge_areas << discarded_area
      discarded_area.discard

      data, = queries_for(KnowledgeAreaContentRecord.order_by_content_record_date)
      printed = page_texts(data[:pages].first).join(' ').tr("\n", ' ')

      expect(printed).to include(record.knowledge_areas.first.description)
      expect(printed).to_not include('Descartada')
    end
  end
end
