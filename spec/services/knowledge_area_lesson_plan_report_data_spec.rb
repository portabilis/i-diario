require 'rails_helper'

RSpec.describe KnowledgeAreaLessonPlanReportData, type: :service do
  let(:header_on_all_pages) { false }
  let(:unity) { Unity.new(name: 'Escola Municipal Exemplo') }
  let(:classroom) { Classroom.new(description: '9º ano A', unity: unity) }
  let(:teacher) { Teacher.new(name: 'Professora Exemplo') }
  let(:entity_configuration) do
    EntityConfiguration.new(entity_name: 'Prefeitura Exemplo', organ_name: 'Secretaria de Educação')
  end
  let(:plans) { [build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7), ['Leitura'])] }
  let(:date_start) { '01/02/2017' }
  let(:date_end) { '28/02/2017' }

  subject(:report) do
    described_class.call(
      entity_configuration: entity_configuration,
      date_start: date_start,
      date_end: date_end,
      knowledge_area_lesson_plans: double('relation', preload: plans),
      teacher: teacher
    )
  end

  before do
    allow(GeneralConfiguration).to receive(:current).and_return(
      GeneralConfiguration.new(display_header_on_all_reports_pages: header_on_all_pages)
    )
    allow(Translator).to receive(:t).and_call_original
    allow(Translator).to receive(:t)
      .with('activerecord.attributes.knowledge_area_content_record.contents')
      .and_return('Conteúdos')
  end

  # Plano em memória: o relatório só lê os dados já carregados. Cada conteúdo é [descrição, posição]
  # e cada área de conhecimento é [id, descrição]; área nula é a que foi descartada.
  def build_plan(start_at, end_at, contents, areas = [[1, 'Linguagens']])
    lesson_plan = LessonPlan.new(start_at: start_at, end_at: end_at, classroom: classroom)
    contents.each_with_index do |(description, position), index|
      lesson_plan.contents_lesson_plans.build(id: index + 1, position: position || index,
                                              content: Content.new(description: description))
    end

    plan = KnowledgeAreaLessonPlan.new(lesson_plan: lesson_plan)
    areas.each do |id, description|
      area = description && KnowledgeArea.new(id: id, description: description)
      plan.knowledge_area_lesson_plan_knowledge_areas.build(knowledge_area: area)
    end
    plan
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
  # nas datas e 150pt nas áreas, e o cabeçalho não fixa nada.
  def prawn_column_widths(rows)
    document = Prawn::Document.new(page_size: 'A4', margin: described_class::MARGIN)
    head = ['Data inicial', 'Data final', 'Áreas de conhecimento', 'Conteúdos'].map do |label|
      document.make_cell(content: label, size: 8, font_style: :bold, padding: [2, 2, 4, 4])
    end
    body = rows.map do |texts|
      texts.each_with_index.map do |text, index|
        options = { content: text, size: 10 }
        options[:width] = [80, 80, 150][index] if index < 3
        document.make_cell(options)
      end
    end

    document.make_table([head] + body, width: document.bounds.width).column_widths
  end

  it 'prints the title of the lesson plans report' do
    expect(all_texts.first).to include('Registros de conteúdos por áreas de conhecimento - Planos de aula')
  end

  it 'identifies the unity and the classroom of the first plan, the current teacher and the period' do
    expect(all_texts.first).to include("Prefeitura Exemplo\nSecretaria de Educação\nEscola Municipal Exemplo",
                                       'Unidade', 'Turma', 'Professor', 'Período', '9º ano A',
                                       'Professora Exemplo', '01/02/2017 a 28/02/2017')
  end

  it 'lays the identification out in two columns, the unity fixed at 240pt as the prawn table does' do
    document = Prawn::Document.new(page_size: 'A4', margin: described_class::MARGIN)
    header = ->(text) { document.make_cell(content: text, size: 8, font_style: :bold, padding: [2, 2, 4, 4]) }
    value = lambda do |text, options = {}|
      document.make_cell({ content: text, size: 10, padding: [0, 2, 4, 4] }.merge(options))
    end
    widths = document.make_table(
      [[header.call('Unidade'), header.call('Turma')],
       [value.call('Escola Municipal Exemplo', width: 240), value.call('9º ano A')],
       [header.call('Professor'), header.call('Período')],
       [value.call('Professora Exemplo'), value.call('01/02/2017 a 28/02/2017')]],
      width: document.bounds.width
    ).column_widths

    expect(text_x('Turma')).to be_within(0.001).of(described_class::MARGIN + 4 + widths.first)
    expect(text_x('Período')).to be_within(0.001).of(described_class::MARGIN + 4 + widths.first)
    expect(text_x('Professor')).to be_within(0.001).of(described_class::MARGIN + 4)
  end

  it 'does not print the discipline in the identification' do
    expect(all_texts.first).to_not include('Disciplina')
  end

  describe 'general information' do
    let(:plans) do
      [
        build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7), %w[Leitura Escrita],
                   [[2, 'Matemática'], [1, 'Linguagens']]),
        build_plan(Date.new(2017, 2, 8), Date.new(2017, 2, 14), ['Gramática'])
      ]
    end

    it 'prints one row per content, repeating the dates and the areas of the plan' do
      texts = all_texts.first

      expect(texts).to include('Data inicial', 'Data final', 'Áreas de conhecimento', 'Conteúdos')
      expect(texts.count('01/02/2017')).to eq(2)
      expect(texts.count('07/02/2017')).to eq(2)
      expect(texts.count('Linguagens, Matemática')).to eq(2)
      expect(texts).to include('Leitura', 'Escrita', '08/02/2017', '14/02/2017', 'Linguagens', 'Gramática')
    end

    it 'uses the custom translation of the content record contents for the contents column' do
      allow(Translator).to receive(:t)
        .with('activerecord.attributes.knowledge_area_content_record.contents')
        .and_return('Objetos de conhecimento')

      expect(all_texts.first).to include('Objetos de conhecimento')
    end
  end

  describe 'knowledge areas of a plan' do
    let(:plans) do
      [build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7), ['Leitura'],
                  [[3, 'Ciências'], [1, 'Linguagens'], [2, nil]])]
    end

    it 'lists them by registration order and leaves out the discarded one' do
      expect(all_texts.first).to include('Linguagens, Ciências')
    end
  end

  describe 'a plan without contents' do
    let(:plans) do
      [
        build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7), []),
        build_plan(Date.new(2017, 2, 8), Date.new(2017, 2, 14), ['Gramática'])
      ]
    end

    it 'prints no row for it' do
      expect(all_texts.first).to include('08/02/2017')
      expect(all_texts.first).to_not include('01/02/2017')
    end
  end

  describe 'contents order' do
    let(:plans) do
      [build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7),
                  [['Sem posição', nil], ['Terceiro', 2], ['Primeiro', 0], ['Segundo empatado', 1],
                   ['Segundo', 1]])]
    end

    before do
      plans.first.lesson_plan.contents_lesson_plans.first.position = nil
      plans.first.lesson_plan.contents_lesson_plans[3].id = 9
    end

    it 'orders by position, then by link, with the link without position last' do
      printed = all_texts.first
      order = ['Primeiro', 'Segundo', 'Segundo empatado', 'Terceiro', 'Sem posição']

      expect(printed.select { |text| order.include?(text) }).to eq(order)
    end
  end

  describe 'column widths' do
    context 'when the contents fill the page width' do
      let(:plans) { [build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7), ['Conteúdo longo ' * 60])] }

      it 'keeps the columns as narrow as the prawn table' do
        widths = prawn_column_widths([['01/02/2017', '07/02/2017', 'Linguagens', ('Conteúdo longo ' * 60).strip]])
        left = described_class::MARGIN + 4

        expect(widths.first(3)).to eq([80, 80, 150])
        expect(text_x('Data final')).to be_within(0.001).of(left + widths[0])
        expect(text_x('Conteúdos')).to be_within(0.001).of(left + widths[0] + widths[1] + widths[2])
      end
    end

    context 'when the contents are short' do
      it 'widens the columns as the prawn table does' do
        widths = prawn_column_widths([%w[01/02/2017 07/02/2017 Linguagens Leitura]])

        expect(widths.first).to be > 100
        expect(text_x('Conteúdos')).to be_within(0.001).of(described_class::MARGIN + 4 + widths.first(3).sum)
      end
    end
  end

  describe 'a content taller than the page' do
    let(:plans) do
      [
        build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7),
                   [Array.new(200) { |index| "linha #{index}" }.join("\n")]),
        build_plan(Date.new(2017, 2, 8), Date.new(2017, 2, 14), ['Gramática'])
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

    it 'prints the dates only on the first part and the column titles on every page' do
      expect(all_texts.map { |texts| texts.count('01/02/2017') }).to eq([1] + [0] * (all_texts.size - 1))
      expect(all_texts.map { |texts| texts.count('Data final') }).to all(eq(1))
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

    def create_plan(contents_count)
      teacher_id = teacher_discipline_classroom.teacher_id
      contents = Array.new(contents_count) do
        @contents_created = @contents_created.to_i + 1
        create(:content, description: "Conteúdo #{@contents_created}")
      end
      lesson_plan = create(:lesson_plan, classroom: teacher_discipline_classroom.classroom, teacher_id: teacher_id,
                                         contents: contents)
      area = teacher_discipline_classroom.discipline.knowledge_area
      plan = create(:knowledge_area_lesson_plan, lesson_plan: lesson_plan, teacher_id: teacher_id,
                                                 knowledge_area_ids: [area.id])
      # A validação exige que as áreas sejam do professor; o vínculo com uma segunda área é criado direto.
      plan.knowledge_area_lesson_plan_knowledge_areas.create!(knowledge_area: create(:knowledge_area))
      plan
    end

    def queries_for(relation)
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
      data = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        described_class.call(entity_configuration: entity_configuration, date_start: date_start, date_end: date_end,
                             knowledge_area_lesson_plans: relation, teacher: teacher)
      end

      [data, queries]
    end

    it 'reads the plans, areas and contents without a query per plan' do
      create_plan(2)
      single_plan_queries = queries_for(KnowledgeAreaLessonPlan.order_by_lesson_plan_date).last

      create_plan(3)
      create_plan(1)
      data, queries = queries_for(KnowledgeAreaLessonPlan.order_by_lesson_plan_date)

      texts = page_texts(data[:pages].first)
      expect(texts.count { |text| text.start_with?('Conteúdo ') }).to eq(6)
      expect(texts).to include(teacher_discipline_classroom.classroom.description)
      # Uma consulta dos planos e uma por associação carregada: vínculos com as áreas, áreas,
      # plano de aula, turma, unidade, vínculos com os conteúdos e conteúdos.
      expect(queries).to eq(8)
      expect(queries).to eq(single_plan_queries)
    end

    it 'leaves out the discarded knowledge area still linked to the plan' do
      plan = create_plan(1)
      discarded_area = create(:knowledge_area, description: 'Descartada')
      plan.knowledge_area_lesson_plan_knowledge_areas.create!(knowledge_area: discarded_area)
      discarded_area.discard

      data, = queries_for(KnowledgeAreaLessonPlan.order_by_lesson_plan_date)
      printed = page_texts(data[:pages].first).join(' ').tr("\n", ' ')

      expect(printed).to include(teacher_discipline_classroom.discipline.knowledge_area.description)
      expect(printed).to_not include('Descartada')
    end
  end
end
