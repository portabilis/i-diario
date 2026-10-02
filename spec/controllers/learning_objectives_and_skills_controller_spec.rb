require 'spec_helper'

RSpec.describe LearningObjectivesAndSkillsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }

  let!(:computing) do
    create(:learning_objectives_and_skill, discipline: 'computing', grades: ['first_year'])
  end
  let!(:portuguese) { create(:learning_objectives_and_skill) }
  let!(:computing_second_year) do
    create(:learning_objectives_and_skill, discipline: 'computing', grades: ['second_year'])
  end
  let!(:child_computing) do
    create(:learning_objectives_and_skill, :child_school, field_of_experience: 'computing')
  end
  let!(:child_other) { create(:learning_objectives_and_skill, :child_school) }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
  end

  def get_index(filter = {})
    get :index, params: { locale: 'pt-BR', filter: filter }
  end

  describe '#index filtering by discipline and field of experience' do
    it 'returns only the records of the discipline' do
      get_index(by_discipline: 'computing')

      expect(assigns(:learning_objectives_and_skills)).to contain_exactly(computing, computing_second_year)
    end

    # "Computação" existe nas duas enumerações: o filtro de componente não pode alcançar o campo de experiência
    it 'does not mix the discipline with the field of experience of the same name' do
      get_index(by_discipline: 'computing')

      expect(assigns(:learning_objectives_and_skills)).not_to include(child_computing)
    end

    it 'returns only the records of the field of experience' do
      get_index(by_field_of_experience: 'computing')

      expect(assigns(:learning_objectives_and_skills)).to contain_exactly(child_computing)
    end

    it 'combines step, discipline and grade' do
      get_index(by_step: 'elementary_school', by_discipline: 'computing', by_grade: 'first_year')

      expect(assigns(:learning_objectives_and_skills)).to contain_exactly(computing)
    end

    it 'combines step and field of experience' do
      get_index(by_step: 'child_school', by_field_of_experience: 'the_me_the_other_and_the_us')

      expect(assigns(:learning_objectives_and_skills)).to contain_exactly(child_other)
    end

    it 'combines description and discipline' do
      computing_algorithms = create(
        :learning_objectives_and_skill,
        discipline: 'computing',
        description: 'Compreender algoritmos simples'
      )
      create(:learning_objectives_and_skill, description: 'Ler algoritmos em voz alta')

      get_index(by_description: 'algoritmo', by_discipline: 'computing')

      expect(assigns(:learning_objectives_and_skills)).to contain_exactly(computing_algorithms)
    end

    it 'ignores a blank filter value' do
      get_index(by_discipline: '')

      expect(assigns(:learning_objectives_and_skills).size).to eq(5)
    end
  end

  describe '#index rendering the discipline/field of experience column' do
    render_views

    # O layout referencia os pacotes do webpack, que não são compilados no ambiente de teste.
    before do
      allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
      allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
    end

    it 'shows the humanized value of each record' do
      get_index

      # Os valores também aparecem no JSON dos filtros do cabeçalho: a asserção recorta o corpo da tabela
      body = Nokogiri::HTML(response.body).css('#resources-tbody').text

      expect(body).to include('Computação')
      expect(body).to include('O eu, o outro e o nós')
    end
  end
end
