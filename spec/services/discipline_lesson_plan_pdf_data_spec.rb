require 'rails_helper'

RSpec.describe DisciplineLessonPlanPdfData, type: :service do
  # Texto de atividades que ocupa mais de uma página, com trechos em negrito.
  let(:long_activities) { "<p>#{(['Leitura <b>compartilhada</b> do texto'] * 400).join(' e ')}</p>" }
  let(:header_on_all_pages) { false }
  let(:lesson_plan_attributes) { {} }
  let(:thematic_unit) { nil }

  let(:unity) { Unity.new(name: 'Escola Municipal Exemplo') }
  let(:classroom) { Classroom.new(description: '9º ano A', unity: unity) }
  let(:discipline) do
    Discipline.new(description: 'Matemática', knowledge_area: KnowledgeArea.new(description: 'Exatas'))
  end
  let(:lesson_plan) do
    LessonPlan.new(
      { classroom: classroom, start_at: Date.new(2017, 3, 1), end_at: Date.new(2017, 3, 10) }
        .merge(lesson_plan_attributes)
    )
  end
  let(:discipline_lesson_plan) do
    DisciplineLessonPlan.new(lesson_plan: lesson_plan, discipline: discipline, thematic_unit: thematic_unit)
  end

  subject(:report) do
    described_class.call(
      entity_configuration: EntityConfiguration.new(entity_name: 'Prefeitura Exemplo', organ_name: 'Secretaria'),
      discipline_lesson_plan: discipline_lesson_plan,
      teacher: Teacher.new(name: 'Professora Exemplo')
    )
  end

  before do
    allow(GeneralConfiguration).to receive(:current).and_return(
      GeneralConfiguration.new(display_header_on_all_reports_pages: header_on_all_pages)
    )
  end

  def plain(text)
    text[:lines].map { |chunks| chunks.map(&:first).join }.join("\n")
  end

  def page_texts(page)
    page[:texts].map { |text| plain(text) }
  end

  def all_texts
    report[:pages].flat_map { |page| page_texts(page) }
  end

  def words
    all_texts.join(' ').split
  end

  describe 'pagination' do
    # Páginas do relatório impresso pelo Prawn com os mesmos textos.
    it 'prints an empty plan in two pages, because each editor box keeps 180pt of space' do
      expect(report[:pages].size).to eq(2)
    end

    context 'with activities longer than a page' do
      let(:lesson_plan_attributes) { { activities: long_activities } }

      it 'continues the box in the next pages' do
        expect(report[:pages].size).to eq(4)
      end

      it 'keeps the formatting of the text that continues in the next page' do
        bold = report[:pages][1][:texts].select { |text| text[:bold] }.map { |text| plain(text).strip }

        expect(bold).to include('compartilhada')
      end

      it 'does not add spaces between the formatted parts of the text that continues' do
        second_page = page_texts(report[:pages][1]).join

        expect(second_page).not_to include('  ')
      end
    end

    context 'with a thematic unit taller than a page' do
      let(:thematic_unit) { "#{(['Unidade temática com texto longo'] * 500).join(' ')} fim" }

      def cell_texts(page)
        page[:texts].select { |text| plain(text).include?('longo') }
      end

      def lowest_full_width_line(page)
        page[:lines].select { |x1, y1, x2, y2| y1 == y2 && x2 - x1 > 500 }.map { |line| line[1] }.max
      end

      it 'starts the cell in the first page and continues it in the next without losing text' do
        expect(report[:pages].size).to eq(4)
        expect(cell_texts(report[:pages][0])).not_to be_empty
        expect(words.count('longo')).to eq(500)
        expect(words).to include('fim')
      end

      it 'ends the piece of the cell at the last line it takes' do
        first_page = report[:pages][0]
        last_line_top = cell_texts(first_page).map { |text| text[:y] }.max

        # Do topo da caixa da última linha até a borda, como na célula do prawn-table: a linha de
        # base fica 9,25pt abaixo do topo da caixa, e a borda 2,07pt (descendente) + 2,31pt
        # (entrelinha) + 4pt (padding) abaixo da linha de base, menos os 2,63pt que o texto desce
        # antes da primeira linha. A borda é encaixada no pixel.
        expect(lowest_full_width_line(first_page) - last_line_top).to be_within(0.5).of(15.0)
      end

      it 'starts the continuation below the top border' do
        second_page = report[:pages][1]
        top_border = second_page[:lines].select { |x1, y1, x2, y2| y1 == y2 && x2 - x1 > 500 }.map { |l| l[1] }.min
        first_line_top = cell_texts(second_page).map { |text| text[:y] }.min

        expect(first_line_top - top_border).to be >= 2
      end
    end
  end

  describe 'header' do
    let(:lesson_plan_attributes) { { activities: long_activities } }

    def title_pages
      report[:pages].each_index.select { |index| page_texts(report[:pages][index]).include?(title) }
    end

    let(:title) { I18n.t('navigation.discipline_lesson_plans') }

    it 'prints the header only on the first page' do
      expect(title_pages).to eq([0])
    end

    context 'when the header is printed on all pages' do
      let(:header_on_all_pages) { true }

      it 'prints the header on every page' do
        expect(title_pages).to eq([0, 1, 2, 3])
      end
    end
  end

  describe 'identification' do
    it 'prints the unity, the discipline, the classroom, the teacher and the period' do
      expect(all_texts).to include(
        'Unidade', 'Escola Municipal Exemplo', 'Disciplina', 'Matemática', 'Turma', '9º ano A', 'Professor',
        'Professora Exemplo', 'Data inicial', '01/03/2017', 'Data final', '10/03/2017'
      )
    end
  end

  describe 'editor boxes' do
    it 'prints a dash for an empty field and nothing for a blank one' do
      lesson_plan.activities = nil
      lesson_plan.resources = ''

      expect(all_texts.count('-')).to eq(6)
    end

    it 'keeps the box height of the printed report: the text height measured with the tags, plus 180pt' do
      lesson_plan.activities = '<p>Texto</p>'
      lesson_plan.resources = '<p>Texto</p>'

      activities_top = report[:pages].first[:texts].find { |text| plain(text) == 'Atividades/metodologia' }[:y]
      resources_top = report[:pages].first[:texts].find { |text| plain(text) == 'Recursos' }[:y]

      # Uma linha de corpo 10 (11,56pt) + 180pt, menos os 5pt que a caixa desconta.
      expect(resources_top - activities_top).to be_within(0.001).of(11.56 + 180 - 5)
    end

    it 'prints the label customized by the network' do
      Translation.find_or_initialize_by(key: 'navigation.resources_by_discipline', group: 'lesson_plans')
                 .update!(translation: 'Recursos didáticos', label: 'Recursos', subgroup: 'fields', order: 37)

      expect(all_texts).to include('Recursos didáticos')
    end

    context 'with tags and entities the Prawn would print as text' do
      let(:lesson_plan_attributes) do
        { curriculum_adaptation: '<div>Primeiro&nbsp;bloco</div><div>Segundo bloco</div>' }
      end

      it 'prints only the text' do
        expect(words).to include('Primeiro', 'bloco', 'Segundo')
        expect(all_texts.join).not_to include('div>', '&nbsp;')
      end
    end
  end

  describe 'links' do
    let(:lesson_plan_attributes) { { bibliography: 'Ver <a href="https://exemplo.com.br">o vídeo</a>' } }

    it 'keeps the address of the link on its text' do
      link = report[:pages].flat_map { |page| page[:texts] }.find { |text| plain(text) == 'o vídeo' }

      expect(link[:link]).to eq('https://exemplo.com.br')
    end
  end

  describe 'additional information' do
    it 'is not printed without an opinion' do
      expect(all_texts).not_to include('Informações adicionais')
    end

    context 'with an opinion' do
      let(:lesson_plan_attributes) { { opinion: 'Parecer <b>favorável</b>' } }

      it 'prints the opinion under its label' do
        expect(all_texts).to include('Informações adicionais', 'Parecer', 'favorável')
      end
    end

    # Com o cabeçalho em todas as páginas e 29 linhas na adaptação curricular, a faixa de título
    # entra no fim da página e sobra menos de 3pt abaixo dela, o que não dá altura à célula.
    context 'when only the title band fits at the end of the page' do
      let(:header_on_all_pages) { true }
      let(:lesson_plan_attributes) do
        { opinion: 'Parecer do plano', curriculum_adaptation: (['linha de adaptação'] * 29).join("\n") }
      end

      it 'continues the opinion in the next page' do
        pages = Timeout.timeout(10) { report[:pages] }

        expect(page_texts(pages[-2])).to include('Informações adicionais')
        expect(page_texts(pages.last)).to include('Parecer', 'Parecer do plano')
      end
    end
  end
end
