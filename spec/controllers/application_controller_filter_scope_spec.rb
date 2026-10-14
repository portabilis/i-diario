require 'rails_helper'

# O banco de teste é compartilhado por checkouts e pode chegar sujo de uma execução anterior.
# Por isso os registros usam código explícito que ordena antes do resto e as asserções
# comparam o efeito da requisição, sem contar linhas da tabela.
RSpec.describe LearningObjectivesAndSkillsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    request.env['REQUEST_PATH'] = ''
  end

  describe '#index filter[...]' do
    let!(:elementary) { create(:learning_objectives_and_skill, code: 'AAA0001') }
    let!(:child) { create(:learning_objectives_and_skill, :child_school, code: 'AAA0002') }

    it 'ignores a SQL fragment sent as a filter name' do
      get :index, params: { locale: 'pt-BR' }
      unfiltered = assigns(:learning_objectives_and_skills).to_a

      get :index, params: { locale: 'pt-BR', filter: { where: '1=0' } }

      expect(assigns(:learning_objectives_and_skills).to_a).to eq(unfiltered)
    end

    it 'does not reach update_all through the filter name' do
      descriptions = [elementary.description, child.description]

      get :index, params: { locale: 'pt-BR', filter: { update_all: "description = 'x'" } }

      expect(LearningObjectivesAndSkill.where(description: 'x')).to be_empty
      expect([elementary.reload.description, child.reload.description]).to eq(descriptions)
    end

    it 'does not reach delete_all through the filter name' do
      count = LearningObjectivesAndSkill.count

      get :index, params: { locale: 'pt-BR', filter: { delete_all: '1=1' } }

      expect(LearningObjectivesAndSkill.count).to eq(count)
      expect(LearningObjectivesAndSkill.where(id: [elementary.id, child.id]).count).to eq(2)
    end

    it 'keeps a legitimate filter working' do
      get :index, params: { locale: 'pt-BR', filter: { by_step: 'child_school' } }

      scoped = assigns(:learning_objectives_and_skills).to_a
      expect(scoped).to include(child)
      expect(scoped).not_to include(elementary)
    end

    it 'keeps the legitimate filter when a refused name comes along' do
      get :index, params: { locale: 'pt-BR', filter: { by_step: 'child_school', where: '1=0' } }

      scoped = assigns(:learning_objectives_and_skills).to_a
      expect(scoped).to include(child)
      expect(scoped).not_to include(elementary)
    end
  end
end
