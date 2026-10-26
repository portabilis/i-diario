require 'rails_helper'

RSpec.describe LearningObjectivesAndSkillsController, type: :controller do
  render_views

  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }

  around do |example|
    entity.using_connection { example.run }
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)

    # O layout referencia os pacotes do webpack, que não são compilados no ambiente de teste.
    # Sem isso a renderização estoura, o tratamento genérico de erro assume e a requisição
    # redireciona antes de o formulário chegar à resposta.
    allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
    allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')
  end

  def filter_input(input_id)
    input = Nokogiri::HTML(response.body).at_css("##{input_id}")
    raise "input ##{input_id} not found in the response" if input.nil?

    input
  end

  # O nome do campo é o que o serialize do formulário manda de volta: sem ele o
  # valor aparece na tela e mesmo assim se perde na busca seguinte.
  it 'fills the code input with the filter from the query string' do
    get :index, params: { locale: 'pt-BR', filter: { by_code: 'EF01LP' } }

    expect(filter_input('filter_by_code')['name']).to eq('filter[by_code]')
    expect(filter_input('filter_by_code')['value']).to eq('EF01LP')
  end

  it 'fills the description input with the filter from the query string' do
    get :index, params: { locale: 'pt-BR', filter: { by_description: 'leitura' } }

    expect(filter_input('filter_by_description')['value']).to eq('leitura')
  end

  it 'fills the step select with the step from the query string' do
    get :index, params: { locale: 'pt-BR', filter: { by_step: 'elementary_school' } }

    expect(filter_input('filter_by_step')['name']).to eq('filter[by_step]')
    expect(filter_input('filter_by_step')['value']).to eq('elementary_school')
  end

  it 'fills the grade select with the grade from the query string' do
    get :index, params: { locale: 'pt-BR', filter: { by_grade: 'first_year' } }

    expect(filter_input('filter_by_grade')['value']).to eq('first_year')
  end

  it 'opens the list without filter when the filter is a scalar value' do
    get :index, params: { locale: 'pt-BR', filter: 'abc' }

    expect(response).to have_http_status(:ok)
    expect(assigns(:filter).to_h).to eq({})
  end

  it 'renders the filter inputs empty without filter' do
    get :index, params: { locale: 'pt-BR' }

    expect(response).to have_http_status(:ok)
    expect(filter_input('filter_by_code')['value']).to be_blank
    expect(filter_input('filter_by_description')['value']).to be_blank
    expect(filter_input('filter_by_step')['value']).to be_blank
    expect(filter_input('filter_by_grade')['value']).to be_blank
  end
end
