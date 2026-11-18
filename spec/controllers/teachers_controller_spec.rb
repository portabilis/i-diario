require 'rails_helper'

RSpec.describe TeachersController, type: :controller do
  render_views

  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  let!(:teacher) { create(:teacher) }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    request.env['REQUEST_PATH'] = ''
  end

  describe '#index format negotiation' do
    it 'refuses a request that does not accept JSON with not acceptable' do
      allow(Honeybadger).to receive(:notify)

      get :index, params: { locale: 'pt-BR' }

      expect(response).to have_http_status(:not_acceptable)
      expect(response.body).to be_empty
      expect(Honeybadger).not_to have_received(:notify)
    end

    it 'lists the teachers for a request that asks for JSON' do
      get :index, params: { locale: 'pt-BR', format: :json }

      expect(response).to have_http_status(:ok)
      expect(listed_teacher_ids).to include(teacher.id)
    end

    # O cliente generico (curl, fetch sem header) manda Accept curinga: como o controller so
    # declara JSON, a negociacao resolve para JSON e a lista continua sendo entregue.
    it 'lists the teachers for a request that accepts any format' do
      request.accept = '*/*'

      get :index, params: { locale: 'pt-BR' }

      expect(response).to have_http_status(:ok)
      expect(listed_teacher_ids).to include(teacher.id)
    end
  end

  def listed_teacher_ids
    JSON.parse(response.body).map { |listed| listed['id'] }
  end
end
