# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CurrentRoleController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  let!(:unity) { create(:unity) }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:current_entity).and_return(entity)
  end

  describe 'GET available_unities' do
    it 'lists the unities of the current context when the filter param is absent' do
      get :available_unities, params: { locale: 'pt-BR', format: :json }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['unities'].map { |unity_json| unity_json['id'] }).to include(unity.id)
    end

    it 'treats a scalar filter as no filter' do
      get :available_unities, params: { locale: 'pt-BR', format: :json, filter: 'abc' }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)).to have_key('unities')
    end

    it 'keeps answering the request that carries the filter' do
      get :available_unities, params: { locale: 'pt-BR', format: :json, filter: { by_unity_id: unity.id } }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['unities'].map { |unity_json| unity_json['id'] }).to include(unity.id)
    end
  end

  describe 'GET available_classrooms' do
    it 'responds with the classrooms key when the filter param is absent' do
      get :available_classrooms, params: { locale: 'pt-BR', format: :json }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)).to have_key('classrooms')
    end
  end

  describe 'GET available_disciplines' do
    it 'responds with the disciplines key when the filter param is absent' do
      get :available_disciplines, params: { locale: 'pt-BR', format: :json }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)).to have_key('disciplines')
    end
  end

  describe 'GET available_school_years' do
    it 'responds with the school_years key when the filter param is absent' do
      get :available_school_years, params: { locale: 'pt-BR', format: :json }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)).to have_key('school_years')
    end
  end

  describe 'GET available_teachers' do
    it 'responds with an empty list when the filter param is absent' do
      get :available_teachers, params: { locale: 'pt-BR', format: :json }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)).to eq('teachers' => [])
    end
  end

  describe 'GET available_teacher_profiles' do
    it 'responds with the teacher_profiles key when the filter param is absent' do
      get :available_teacher_profiles, params: { locale: 'pt-BR', format: :json }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)).to have_key('teacher_profiles')
    end
  end
end
