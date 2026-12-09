require 'rails_helper'

RSpec.describe DisciplineLessonPlanReportData, type: :service do
  let(:header_on_all_pages) { false }
  let(:unity) { Unity.new(name: 'Escola Municipal Exemplo') }
  let(:classroom) { Classroom.new(description: '9º ano A', unity: unity) }
  let(:discipline) { Discipline.new(description: 'Língua Portuguesa', knowledge_area: KnowledgeArea.new) }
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
      discipline_lesson_plans: double('relation', preload: plans),
      teacher: teacher
    )
  end

  before do
    allow(GeneralConfiguration).to receive(:current).and_return(
      GeneralConfiguration.new(display_header_on_all_reports_pages: header_on_all_pages)
    )
    allow(Translator).to receive(:t)
      .with('activerecord.attributes.discipline_content_record.contents')
      .and_return('Conteúdos')
  end

  # Plano em memória: o relatório só lê os dados já carregados. Cada conteúdo é [descrição, posição].
  def build_plan(start_at, end_at, contents)
    lesson_plan = LessonPlan.new(start_at: start_at, end_at: end_at, classroom: classroom)
    contents.each_with_index do |(description, position), index|
      lesson_plan.contents_lesson_plans.build(id: index + 1, position: position || index,
                                              content: Content.new(description: description))
    end

    DisciplineLessonPlan.new(lesson_plan: lesson_plan, discipline: discipline)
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

  # Larguras que o prawn-table dá à tabela de informações gerais: as datas fixam 60pt só no
  # cabeçalho.
  def prawn_column_widths(rows)
    document = Prawn::Document.new(page_size: 'A4', margin: described_class::MARGIN)
    head = ['Data inicial', 'Data final', 'Conteúdos'].each_with_index.map do |label, index|
      options = { content: label, size: 8, font_style: :bold, padding: [2, 2, 4, 4] }
      options[:width] = 60 if index < 2
      document.make_cell(options)
    end
    body = rows.map { |texts| texts.map { |text| document.make_cell(content: text, size: 10) } }

    document.make_table([head] + body, width: document.bounds.width).column_widths
  end

  it 'prints the title of the lesson plans report' do
    expect(all_texts.first).to include('Registros de conteúdos por disciplina - Planos de aula')
  end

  it 'identifies the unity and the classroom of the first plan, the current teacher and the period' do
    expect(all_texts.first).to include("Prefeitura Exemplo\nSecretaria de Educação\nEscola Municipal Exemplo",
                                       'Língua Portuguesa', '9º ano A', 'Professora Exemplo',
                                       '01/02/2017 a 28/02/2017')
  end

  describe 'general information' do
    let(:plans) do
      [
        build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7), %w[Leitura Escrita]),
        build_plan(Date.new(2017, 2, 8), Date.new(2017, 2, 14), ['Gramática'])
      ]
    end

    it 'prints one row per plan with the start date, the end date and the contents' do
      expect(all_texts.first).to include('Data inicial', 'Data final', 'Conteúdos', '01/02/2017', '07/02/2017',
                                         'Leitura, Escrita', '08/02/2017', '14/02/2017', 'Gramática')
    end

    it 'uses the custom translation of the content record contents for the contents column' do
      allow(Translator).to receive(:t)
        .with('activerecord.attributes.discipline_content_record.contents')
        .and_return('Objetos de conhecimento')

      expect(all_texts.first).to include('Objetos de conhecimento')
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
      expect(all_texts.first).to include('Primeiro, Segundo, Segundo empatado, Terceiro, Sem posição')
    end
  end

  describe 'column widths' do
    context 'when the contents fill the page width' do
      let(:plans) { [build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7), ['Conteúdo longo ' * 60])] }

      it 'keeps the date columns as narrow as the prawn table' do
        widths = prawn_column_widths([['01/02/2017', '07/02/2017', ('Conteúdo longo ' * 60).strip]])
        left = described_class::MARGIN + 4

        expect(text_x('Data final')).to be_within(0.001).of(left + widths[0])
        expect(text_x('Conteúdos')).to be_within(0.001).of(left + widths[0] + widths[1])
      end
    end

    context 'when the contents are short' do
      let(:plans) { [build_plan(Date.new(2017, 2, 1), Date.new(2017, 2, 7), ['Leitura'])] }

      it 'widens the date columns as the prawn table does' do
        widths = prawn_column_widths([%w[01/02/2017 07/02/2017 Leitura]])

        expect(widths.first).to be > 100
        expect(text_x('Conteúdos')).to be_within(0.001).of(described_class::MARGIN + 4 + widths[0] + widths[1])
      end
    end
  end

  describe 'a plan taller than the page' do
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

    it 'prints both dates only on the first part' do
      expect(all_texts.map { |texts| texts.count('01/02/2017') }).to eq([1] + [0] * (all_texts.size - 1))
      expect(all_texts.map { |texts| texts.count('07/02/2017') }).to eq([1] + [0] * (all_texts.size - 1))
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

    it 'reads the plans, contents and names in the order of the plan without a query per plan' do
      teacher_id = teacher_discipline_classroom.teacher_id
      # Descrições longas o bastante para os conteúdos quebrarem em mais de uma linha na célula.
      contents = %w[Leitura Escrita Oralidade].map do |topic|
        create(:content, description: "#{topic} e interpretação de textos narrativos, informativos e poéticos")
      end
      lesson_plan = create(:lesson_plan, classroom: teacher_discipline_classroom.classroom, teacher_id: teacher_id,
                                         contents: contents)
      create(:discipline_lesson_plan, lesson_plan: lesson_plan, teacher_id: teacher_id,
                                      discipline_id: teacher_discipline_classroom.discipline_id)
      lesson_plan.contents_lesson_plans.where(content_id: contents[0].id).update_all(position: 2)
      lesson_plan.contents_lesson_plans.where(content_id: contents[2].id).update_all(position: nil)
      relation = DisciplineLessonPlan.where(lesson_plan_id: lesson_plan.id).order_by_lesson_plan_date
      expected = lesson_plan.contents_ordered.map(&:to_s).join(', ')

      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
      data = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        described_class.call(entity_configuration: entity_configuration, date_start: date_start, date_end: date_end,
                             discipline_lesson_plans: relation, teacher: teacher)
      end

      # A quebra de linha da célula cai num espaço, que a junção das linhas devolve.
      texts = page_texts(data[:pages].first).map { |text| text.tr("\n", ' ') }
      expect(texts).to include(expected, teacher_discipline_classroom.classroom.description)
      # Uma consulta dos planos e uma por associação carregada: disciplina, área de conhecimento,
      # plano de aula, turma, unidade, vínculos com os conteúdos e conteúdos.
      expect(queries).to eq(8)
    end
  end
end
