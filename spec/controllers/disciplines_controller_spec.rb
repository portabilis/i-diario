require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe DisciplinesController, type: :controller do
  include_context 'teacher profile on a knowledge area grouper'

  describe 'GET #index' do
    it 'lists the real disciplines of the area when without_grouper is given' do
      get :index, params: {
        locale: 'pt-BR', classroom_id: grouped_classroom.id, without_grouper: true, format: :json
      }

      expect(assigns(:disciplines)).to include(real_discipline)
      expect(assigns(:disciplines)).not_to include(grouper_discipline)
    end

    it 'keeps the grouper in place of the real disciplines without the parameter' do
      get :index, params: { locale: 'pt-BR', classroom_id: grouped_classroom.id, format: :json }

      expect(assigns(:disciplines)).to include(grouper_discipline)
      expect(assigns(:disciplines)).not_to include(real_discipline)
    end
  end

  describe 'GET #by_classroom' do
    it 'returns the real disciplines of the area when without_grouper is given' do
      get :by_classroom, params: {
        locale: 'pt-BR', classroom_id: grouped_classroom.id, without_grouper: true, format: :json
      }

      disciplines = JSON.parse(response.body)['disciplines']

      expect(disciplines.map { |discipline| discipline['table']['name'] }).to eq([real_discipline.description])
    end
  end
end
