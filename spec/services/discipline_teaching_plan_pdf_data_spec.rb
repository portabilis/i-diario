require 'rails_helper'

RSpec.describe DisciplineTeachingPlanPdfData, type: :service do
  # Texto de metodologia que ocupa mais de uma página, com trechos em negrito.
  let(:long_methodology) { "<p>#{(['Leitura <b>compartilhada</b> do texto'] * 400).join(' e ')}</p>" }
  let(:header_on_all_pages) { false }
  let(:teaching_plan_attributes) { {} }
  let(:thematic_unit) { nil }

  let(:unity) { Unity.new(name: 'Escola Municipal Exemplo') }
  let(:discipline) do
    Discipline.new(description: 'Matemática', knowledge_area: KnowledgeArea.new(description: 'Exatas'))
  end
  let(:school_term_type) { SchoolTermType.new(description: 'Trimestre') }
  let(:teaching_plan) do
    TeachingPlan.new(
      {
        unity: unity, grade: Grade.new(description: '9º ano'), teacher: Teacher.new(name: 'Professora Exemplo'),
        year: 2017, school_term_type: school_term_type,
        school_term_type_step: SchoolTermTypeStep.new(step_number: 2, school_term_type: school_term_type)
      }.merge(teaching_plan_attributes)
    )
  end
  let(:discipline_teaching_plan) do
    DisciplineTeachingPlan.new(teaching_plan: teaching_plan, discipline: discipline, thematic_unit: thematic_unit)
  end

  subject(:report) do
    described_class.call(
      entity_configuration: EntityConfiguration.new(entity_name: 'Prefeitura Exemplo', organ_name: 'Secretaria'),
      discipline_teaching_plan: discipline_teaching_plan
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

  def label_top(label)
    report[:pages].first[:texts].find { |text| plain(text) == label }[:y]
  end

  describe 'pagination' do
    # Páginas do relatório impresso pelo Prawn com os mesmos textos.
    it 'prints an empty plan in two pages, because each box keeps 180pt of space' do
      expect(report[:pages].size).to eq(2)
    end

    context 'with a methodology longer than a page' do
      let(:teaching_plan_attributes) { { methodology: long_methodology } }

      it 'continues the box in the next pages' do
        expect(report[:pages].size).to eq(4)
      end

      it 'keeps the formatting of the text that continues in the next page' do
        bold = report[:pages][2][:texts].select { |text| text[:bold] }.map { |text| plain(text).strip }

        expect(bold).to include('compartilhada')
      end

      it 'does not add spaces between the formatted parts of the text that continues' do
        expect(page_texts(report[:pages][2]).join).not_to include('  ')
      end
    end
  end

  describe 'text that ends in blank lines' do
    # As linhas em branco passam do fim da caixa, que vai até o fim da página.
    let(:teaching_plan_attributes) { { references: "Referência do plano#{"\n" * 120}" } }

    it 'does not open a page only for the blank lines left over' do
      expect(report[:pages].size).to eq(2)
      expect(page_texts(report[:pages].last)).to include('Referência do plano')
    end
  end

  describe 'header' do
    let(:teaching_plan_attributes) { { methodology: long_methodology } }
    let(:title) { I18n.t('navigation.discipline_teaching_plans') }

    def title_pages
      report[:pages].each_index.select { |index| page_texts(report[:pages][index]).include?(title) }
    end

    it 'prints the header only on the first page' do
      expect(title_pages).to eq([0])
    end

    context 'when the header is printed on all pages' do
      let(:header_on_all_pages) { true }

      it 'prints the header on every page' do
        expect(title_pages).to eq((0...report[:pages].size).to_a)
      end
    end
  end

  describe 'identification' do
    it 'prints the unity, the discipline, the grade, the teacher, the year and the school term step' do
      expect(all_texts).to include(
        'Unidade', 'Escola Municipal Exemplo', 'Disciplina', 'Matemática', 'Série', '9º ano', 'Professor',
        'Professora Exemplo', 'Ano', '2017', 'Período escolar', '2º Trimestre'
      )
    end

    context 'without a teacher' do
      let(:teaching_plan_attributes) { { teacher: nil } }

      it 'prints a dash as the teacher' do
        teacher_value = report[:pages].first[:texts].find { |text| plain(text) == 'Professor' }
        values_below = report[:pages].first[:texts].select do |text|
          text[:x] == teacher_value[:x] && text[:y] > teacher_value[:y]
        end

        expect(plain(values_below.min_by { |text| text[:y] })).to eq('-')
      end
    end

    context 'with a yearly plan' do
      let(:school_term_type) do
        SchoolTermType.find_by(description: 'Anual') || create(:school_term_type, description: 'Anual')
      end

      it 'prints the school term type instead of the step' do
        expect(all_texts).to include('Anual')
        expect(all_texts).not_to include('2º Anual')
      end
    end
  end

  describe 'teaching plan table' do
    it 'prints only the title band, with the thematic unit box only when there is one' do
      expect(all_texts).to include(I18n.t('navigation.teaching_plans_menu'))
      expect(all_texts).not_to include(I18n.t('activerecord.attributes.discipline_teaching_plan.thematic_unit'))
    end

    context 'with a thematic unit' do
      let(:thematic_unit) { 'Números e <b>álgebra</b>' }

      it 'prints it in an editor box before the contents' do
        thematic_unit_label = I18n.t('activerecord.attributes.discipline_teaching_plan.thematic_unit')
        contents_label = I18n.t('activerecord.attributes.discipline_teaching_plan.contents')

        expect(words).to include('Números', 'álgebra')
        # Uma linha de corpo 10 (11,56pt) + 180pt, menos os 5pt que a caixa desconta.
        expect(label_top(contents_label) - label_top(thematic_unit_label)).to be_within(0.001).of(11.56 + 180 - 5)
      end
    end
  end

  describe 'contents and objectives' do
    it 'prints a dash when there is none' do
      # Conteúdos, objetivos, metodologia, avaliação e referências.
      expect(all_texts.count('-')).to eq(5)
    end

    context 'with a saved plan' do
      let(:discipline_teaching_plan) do
        create(
          :discipline_teaching_plan,
          thematic_unit: nil,
          teaching_plan: create(
            :teaching_plan,
            :with_teacher_discipline_classroom,
            contents: [create(:content, description: 'Frações'), create(:content, description: 'Decimais')],
            objectives: [create(:objective, description: 'Comparar números')]
          )
        )
      end

      it 'prints them in the order of the plan, one per line' do
        expect(all_texts).to include('Frações', 'Decimais', 'Comparar números')
        expect(all_texts.index('Frações')).to be < all_texts.index('Decimais')
      end
    end
  end

  describe 'editor boxes' do
    it 'keeps the box height of the printed report also for the contents: the text height plus 180pt' do
      contents_label = I18n.t('activerecord.attributes.discipline_teaching_plan.contents')
      objectives_label = I18n.t('activerecord.attributes.discipline_teaching_plan.objectives')

      # Uma linha de corpo 10 (11,56pt) + 180pt, menos os 5pt que a caixa desconta.
      expect(label_top(objectives_label) - label_top(contents_label)).to be_within(0.001).of(11.56 + 180 - 5)
    end

    it 'prints the label customized by the network' do
      Translation.find_or_initialize_by(key: 'navigation.methodology_by_discipline', group: 'teaching_plans')
                 .update!(translation: 'Estratégias', label: 'Metodologia', subgroup: 'fields', order: 25)

      expect(all_texts).to include('Estratégias')
      expect(all_texts).not_to include('Metodologia')
    end

    context 'with tags and entities the Prawn would print as text' do
      let(:teaching_plan_attributes) { { evaluation: '<div>Primeiro&nbsp;bloco</div><div>Segundo bloco</div>' } }

      it 'prints only the text' do
        expect(words).to include('Primeiro', 'bloco', 'Segundo')
        expect(all_texts.join).not_to include('div>', '&nbsp;')
      end
    end

    context 'with a link in the references' do
      let(:teaching_plan_attributes) { { references: 'Ver <a href="https://exemplo.com.br">o vídeo</a>' } }

      it 'keeps the address of the link on its text' do
        link = report[:pages].flat_map { |page| page[:texts] }.find { |text| plain(text) == 'o vídeo' }

        expect(link[:link]).to eq('https://exemplo.com.br')
      end
    end
  end
end
