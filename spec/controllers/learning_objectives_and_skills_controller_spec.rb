require 'rails_helper'

RSpec.describe LearningObjectivesAndSkillsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }

  # A migração de seed carrega o currículo do BNCC, e a listagem é paginada em
  # 10: o currículo semeado entraria na conta das asserções e ocuparia as
  # primeiras páginas. O truncation do `before(:suite)` limpa só a conexão
  # padrão de teste, então o currículo continua lá quando a entidade aponta
  # para outro banco. Este hook vem antes dos `let!` porque cada `let!` é um
  # hook próprio que cria a massa do exemplo, e ela precisa encontrar a tabela
  # vazia. A exclusão cai na transação do DatabaseCleaner e o currículo volta
  # no fim do exemplo.
  before { LearningObjectivesAndSkill.delete_all }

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
    # A entidade ativa da request é dada aqui, e não resolvida pelo domínio: a
    # resolução depende de `entities` estar no banco que a entidade aponta. A
    # request continua trocando de conexão pelo `handle_customer`, como em
    # spec/controllers/ieducar_api_exam_postings_controller_spec.rb.
    allow(controller).to receive(:current_entity).and_return(entity)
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

  describe '#index authorization' do
    # A listagem pagina no apply_scopes: sem a autorização antes dele, a página já foi
    # consultada no banco antes de a policy recusar
    it 'denies the request before building the scope when the role has no permission' do
      teacher = create(:user, :with_user_role_teacher, admin: false)

      allow(controller).to receive(:authorize).and_call_original
      expect(controller).not_to receive(:apply_scopes)

      sign_out(user)
      sign_in(teacher)

      get_index(by_discipline: 'computing')

      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(I18n.t('pundit.default'))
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
