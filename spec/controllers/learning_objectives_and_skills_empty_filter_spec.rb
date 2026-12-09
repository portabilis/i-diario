# frozen_string_literal: true

require 'rails_helper'

RSpec.describe LearningObjectivesAndSkillsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  describe '#index with the select2 empty option as filter' do
    let(:user) { create(:user, :with_user_role_administrator) }
    let!(:elementary) { create(:learning_objectives_and_skill) }
    let!(:child) { create(:learning_objectives_and_skill, :child_school) }

    before do
      sign_in(user)
      allow(controller).to receive(:authorize).and_return(true)
    end

    it 'ignores the empty option instead of filtering by it' do
      get :index, params: { locale: 'pt-BR', filter: { by_step: 'empty' } }

      expect(assigns(:learning_objectives_and_skills)).to contain_exactly(elementary, child)
    end

    it 'keeps applying the other filters sent with the empty option' do
      get :index, params: { locale: 'pt-BR', filter: { by_step: 'child_school', by_grade: 'empty' } }

      expect(assigns(:learning_objectives_and_skills)).to contain_exactly(child)
    end
  end
end
