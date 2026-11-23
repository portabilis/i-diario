require 'rails_helper'

RSpec.describe KnowledgeAreaLessonPlanPdfData, type: :service do
  let(:header_on_all_pages) { false }
  let(:remove_objectives) { false }
  let(:lesson_plan_attributes) { {} }
  let(:experience_fields) { nil }

  let(:unity) { Unity.new(name: 'Escola Municipal Exemplo') }
  let(:classroom) { Classroom.new(description: '1º ano A', unity: unity) }
  let(:lesson_plan) do
    LessonPlan.new(
      { classroom: classroom, start_at: Date.new(2017, 3, 1), end_at: Date.new(2017, 3, 10) }
        .merge(lesson_plan_attributes)
    )
  end
  let(:knowledge_area_lesson_plan) do
    KnowledgeAreaLessonPlan.new(lesson_plan: lesson_plan, experience_fields: experience_fields)
  end

  subject(:report) do
    described_class.call(
      entity_configuration: EntityConfiguration.new(entity_name: 'Prefeitura Exemplo', organ_name: 'Secretaria'),
      knowledge_area_lesson_plan: knowledge_area_lesson_plan,
      teacher: Teacher.new(name: 'Professora Exemplo')
    )
  end

  before do
    allow(GeneralConfiguration).to receive(:current).and_return(
      GeneralConfiguration.new(display_header_on_all_reports_pages: header_on_all_pages,
                               remove_lesson_plan_objectives: remove_objectives)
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

  def page_with(text)
    report[:pages].index { |page| page_texts(page).include?(text) }
  end

  it 'prints the knowledge area lesson plans title' do
    expect(all_texts).to include(I18n.t('navigation.knowledge_area_lesson_plans'))
  end

  describe 'identification' do
    it 'prints the unity, the knowledge areas, the classroom, the teacher and the period' do
      expect(all_texts).to include(
        'Unidade', 'Escola Municipal Exemplo', 'Áreas de conhecimento', 'Turma', '1º ano A', 'Professor',
        'Professora Exemplo', 'Data inicial', '01/03/2017', 'Data final', '10/03/2017'
      )
    end

    it 'gives each date one of the four columns and the teacher two, as in the printed report' do
      first_page = report[:pages].first[:texts]
      x_of = ->(label) { first_page.find { |text| plain(text) == label }[:x] }

      date_column = x_of.call('Data final') - x_of.call('Data inicial')
      teacher_columns = x_of.call('Data inicial') - x_of.call('Professor')

      expect(date_column).to be < teacher_columns
    end

    context 'with knowledge areas saved for the plan' do
      let!(:mathematics) { create(:knowledge_area, description: 'Matemática') }
      let!(:languages) { create(:knowledge_area, description: 'Linguagens') }
      let!(:discarded) { create(:knowledge_area, description: 'Área descartada') }
      let(:knowledge_area_lesson_plan) do
        create(:knowledge_area_lesson_plan, :with_teacher_discipline_classroom, knowledge_area_ids: [languages.id])
      end
      let(:lesson_plan) { knowledge_area_lesson_plan.lesson_plan }

      # Vínculos gravados fora da ordem do cadastro das áreas, e a primeira área atualizada depois
      # das outras: sem ordenação, o banco devolve as áreas na ordem física da tabela, em que a
      # linha atualizada vai para o fim.
      before do
        [discarded, mathematics].each do |knowledge_area|
          KnowledgeAreaLessonPlanKnowledgeArea.create!(knowledge_area_lesson_plan: knowledge_area_lesson_plan,
                                                       knowledge_area: knowledge_area)
        end
        discarded.discard
        mathematics.touch
        knowledge_area_lesson_plan.reload
      end

      it 'prints the areas that still exist, in the order they were registered' do
        expect(all_texts).to include('Matemática, Linguagens')
        expect(words).not_to include('descartada')
      end
    end
  end

  describe 'class plan' do
    it 'prints only the title band without experience fields' do
      expect(all_texts).to include(I18n.t('navigation.lesson_plans_menu'))
      expect(all_texts).not_to include(I18n.t('activerecord.attributes.knowledge_area_lesson_plan.experience_fields'))
    end

    context 'with experience fields' do
      let(:experience_fields) { 'O eu, o outro e o <b>nós</b>' }

      it 'prints them under their label' do
        expect(all_texts).to include(I18n.t('activerecord.attributes.knowledge_area_lesson_plan.experience_fields'))
        expect(words).to include('outro', 'nós')
      end
    end

    context 'with experience fields taller than a page' do
      let(:experience_fields) { "#{(['Campo de experiência com texto longo'] * 500).join(' ')} fim" }

      it 'continues them in the next page without losing text' do
        expect(report[:pages].size).to eq(4)
        expect(words.count('longo')).to eq(500)
        expect(words).to include('fim')
      end
    end
  end

  describe 'objectives' do
    let(:objectives_label) { I18n.t('activerecord.attributes.knowledge_area_lesson_plan.objectives') }

    it 'prints the objectives box' do
      expect(all_texts).to include(objectives_label)
    end

    context 'when the general configuration removes the objectives of the lesson plans' do
      let(:remove_objectives) { true }

      it 'does not print the objectives box' do
        expect(all_texts).to include(I18n.t('activerecord.attributes.knowledge_area_lesson_plan.contents'))
        expect(all_texts).not_to include(objectives_label)
      end
    end
  end

  describe 'editor boxes' do
    it 'prints the label customized by the network for the knowledge area lesson plans' do
      Translation.find_or_initialize_by(key: 'navigation.resources_by_knowledge_area', group: 'lesson_plans')
                 .update!(translation: 'Recursos didáticos', label: 'Recursos', subgroup: 'fields', order: 37)
      Translation.find_or_initialize_by(key: 'navigation.avaliation_by_discipline', group: 'lesson_plans')
                 .update!(translation: 'Avaliação da disciplina', label: 'Avaliação', subgroup: 'fields', order: 38)

      expect(all_texts).to include('Recursos didáticos', 'Avaliação')
      expect(all_texts).not_to include('Avaliação da disciplina')
    end
  end

  describe 'additional information' do
    it 'is not printed without an opinion' do
      expect(all_texts).not_to include('Informações adicionais')
    end

    # Com 35 linhas na adaptação curricular, a tabela do parecer chega com 39pt livres na segunda
    # página: a faixa de título caberia, mas a tabela começa na página seguinte.
    context 'when less than 45pt are left for the opinion table' do
      let(:lesson_plan_attributes) do
        { opinion: 'Parecer do plano', curriculum_adaptation: (['linha de adaptação'] * 35).join("\n") }
      end

      it 'starts the table in the next page' do
        expect(report[:pages].size).to eq(3)
        expect(page_with('Adaptação curricular')).to eq(1)
        expect(page_with('Informações adicionais')).to eq(2)
        expect(page_texts(report[:pages].last)).to include('Parecer', 'Parecer do plano')
      end
    end
  end
end
