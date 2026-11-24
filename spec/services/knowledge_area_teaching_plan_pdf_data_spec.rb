require 'rails_helper'

RSpec.describe KnowledgeAreaTeachingPlanPdfData, type: :service do
  # Texto de metodologia que ocupa mais de uma página.
  let(:long_methodology) { "<p>#{(['Leitura <b>compartilhada</b> do texto'] * 400).join(' e ')}</p>" }
  let(:header_on_all_pages) { false }
  let(:teaching_plan_attributes) { {} }
  let(:experience_fields) { nil }

  let(:unity) { Unity.new(name: 'Escola Municipal Exemplo') }
  let(:school_term_type) { SchoolTermType.new(description: 'Trimestre') }
  let(:teaching_plan) do
    TeachingPlan.new(
      {
        unity: unity, grade: Grade.new(description: 'Pré-escola'), teacher: Teacher.new(name: 'Professora Exemplo'),
        year: 2017, school_term_type: school_term_type,
        school_term_type_step: SchoolTermTypeStep.new(step_number: 2, school_term_type: school_term_type)
      }.merge(teaching_plan_attributes)
    )
  end
  let(:knowledge_area_teaching_plan) do
    KnowledgeAreaTeachingPlan.new(teaching_plan: teaching_plan, experience_fields: experience_fields)
  end

  subject(:report) do
    described_class.call(
      entity_configuration: EntityConfiguration.new(entity_name: 'Prefeitura Exemplo', organ_name: 'Secretaria'),
      knowledge_area_teaching_plan: knowledge_area_teaching_plan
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

  def value_below(label)
    label_text = report[:pages].first[:texts].find { |text| plain(text) == label }
    below = report[:pages].first[:texts].select { |text| text[:x] == label_text[:x] && text[:y] > label_text[:y] }

    plain(below.min_by { |text| text[:y] })
  end

  describe 'header' do
    let(:teaching_plan_attributes) { { methodology: long_methodology } }
    let(:title) { I18n.t('navigation.knowledge_area_teaching_plans') }

    def title_pages
      report[:pages].each_index.select { |index| page_texts(report[:pages][index]).include?(title) }
    end

    it 'prints the title of the knowledge area teaching plans only on the first page' do
      expect(report[:pages].size).to eq(4)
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
    it 'prints the unity, the grade, the teacher, the year and the school term step' do
      expect(all_texts).to include(
        'Unidade', 'Escola Municipal Exemplo', 'Áreas de conhecimento', 'Série', 'Pré-escola', 'Professor',
        'Professora Exemplo', 'Ano', '2017', 'Período escolar', '2º Trimestre'
      )
    end

    context 'without a teacher' do
      let(:teaching_plan_attributes) { { teacher: nil } }

      it 'prints a dash as the teacher' do
        expect(value_below('Professor')).to eq('-')
      end
    end

    context 'with a saved plan' do
      let(:languages) { create(:knowledge_area, description: 'Linguagens') }
      let(:nature) { create(:knowledge_area, description: 'Ciências da Natureza') }
      let(:discarded) { create(:knowledge_area, description: 'Área descartada') }
      let(:knowledge_area_teaching_plan) do
        create(:knowledge_area_teaching_plan, teaching_plan: create(:teaching_plan, :with_teacher_discipline_classroom),
                                              knowledge_areas: [languages, nature, discarded])
      end

      before { discarded.discard }

      it 'prints the knowledge areas that still exist, joined by commas' do
        expect(value_below('Áreas de conhecimento')).to eq('Linguagens, Ciências da Natureza')
      end
    end
  end

  describe 'teaching plan table' do
    let(:experience_fields_label) { I18n.t('activerecord.attributes.knowledge_area_teaching_plan.experience_fields') }

    it 'prints only the title band, with the experience fields box only when there are some' do
      expect(all_texts).to include(I18n.t('navigation.teaching_plans_menu'))
      expect(all_texts).not_to include(experience_fields_label)
    end

    context 'with experience fields' do
      let(:experience_fields) { 'O eu, o outro e o <b>nós</b>' }

      it 'prints them in an editor box before the contents' do
        contents_label = I18n.t('activerecord.attributes.knowledge_area_teaching_plan.contents')

        expect(words).to include('outro', 'nós')
        # Uma linha de corpo 10 (11,56pt) + 180pt, menos os 5pt que a caixa desconta.
        expect(label_top(contents_label) - label_top(experience_fields_label)).to be_within(0.001).of(11.56 + 180 - 5)
      end
    end
  end

  describe 'contents and objectives' do
    it 'prints a dash when there is none' do
      # Conteúdos, objetivos, metodologia, avaliação e referências.
      expect(all_texts.count('-')).to eq(5)
    end

    context 'with a saved plan' do
      let(:knowledge_area_teaching_plan) do
        create(
          :knowledge_area_teaching_plan,
          teaching_plan: create(
            :teaching_plan,
            :with_teacher_discipline_classroom,
            contents: [create(:content, description: 'Cores'), create(:content, description: 'Formas')],
            objectives: [create(:objective, description: 'Reconhecer cores')]
          ),
          knowledge_areas: [create(:knowledge_area)]
        )
      end

      it 'prints them in the order of the plan, one per line' do
        expect(all_texts).to include('Cores', 'Formas', 'Reconhecer cores')
        expect(all_texts.index('Cores')).to be < all_texts.index('Formas')
      end
    end
  end

  describe 'labels' do
    def customize(key, text)
      Translation.find_or_initialize_by(key: key, group: 'teaching_plans')
                 .update!(translation: text, label: text, subgroup: 'fields', order: 25)
    end

    it 'prints the editor labels customized for the knowledge area plans' do
      customize('navigation.methodology_by_knowledge_area', 'Estratégias')
      customize('navigation.methodology_by_discipline', 'Metodologia da disciplina')

      expect(all_texts).to include('Estratégias')
      expect(all_texts).not_to include('Metodologia', 'Metodologia da disciplina')
    end

    it 'prints the objectives with the label customized for the knowledge area plans, as the form does' do
      customize('activerecord.attributes.knowledge_area_teaching_plan.objectives', 'Objetivos da área')
      customize('activerecord.attributes.discipline_teaching_plan.objectives', 'Habilidades')

      expect(all_texts).to include('Objetivos da área')
      expect(all_texts).not_to include('Habilidades')
    end
  end
end
