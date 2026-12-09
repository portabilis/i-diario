require 'rails_helper'

RSpec.describe ContentsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  let(:teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) do
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      :with_classroom_semester_steps,
      :score_type_numeric,
      teacher: teacher,
      discipline: discipline
    )
  end
  let!(:content_record) do
    create(:content_record, :with_contents, teacher: teacher, classroom: classroom)
  end
  let(:content) { content_record.contents.first }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    request.env['REQUEST_PATH'] = ''
    allow(controller).to receive(:current_teacher).and_return(teacher)
    allow(controller).to receive(:current_teacher_id).and_return(teacher.id)
  end

  describe '#index' do
    it 'lists the contents of the teacher' do
      get :index, params: { locale: 'pt-BR', format: :json }

      expect(response).to have_http_status(:ok)
      expect(listed_descriptions).to eq([content.description])
    end

    it 'ignores the text search term and keeps listing the contents of the teacher' do
      get :index, params: { locale: 'pt-BR', q: 'term', format: :json }

      expect(response).to have_http_status(:ok)
      expect(listed_descriptions).to eq([content.description])
    end

    # O q e o filter[...] são aplicados na mesma cadeia de escopos: o termo recusado não pode
    # interrompê-la, senão o filtro legítimo que vem depois deixa de filtrar.
    it 'keeps applying the filter that comes along with the text search term' do
      get :index, params: {
        locale: 'pt-BR',
        q: 'term',
        filter: { start_with_description: 'zzz-nao-existe' },
        format: :json
      }

      expect(response).to have_http_status(:ok)
      expect(listed_descriptions).to be_empty
    end
  end

  describe '#index format negotiation' do
    it 'refuses a request that does not accept JSON with not acceptable' do
      allow(Honeybadger).to receive(:notify)

      get :index, params: { locale: 'pt-BR' }

      expect(response).to have_http_status(:not_acceptable)
      expect(response.body).to be_empty
      expect(Honeybadger).not_to have_received(:notify)
    end

    # A recusa tem de acontecer antes do corpo da action: sem isso o pedido HTML
    # executa as consultas e so estoura no template ausente.
    it 'refuses before running the content fetchers' do
      allow(Honeybadger).to receive(:notify)

      get :index, params: {
        locale: 'pt-BR',
        fetch_for_discipline_records: true,
        classroom_id: 0,
        discipline_id: 0,
        date: '2026-01-01'
      }

      expect(response).to have_http_status(:not_acceptable)
      expect(Honeybadger).not_to have_received(:notify)
    end

    # O autocomplete de conteudos pede a URL sem extensao e negocia JSON pelo cabecalho Accept.
    it 'lists the contents for an ajax request that accepts JSON without the extension' do
      request.accept = 'application/json, text/javascript, */*; q=0.01'

      get :index, params: { locale: 'pt-BR', filter: { by_description: content.description } }, xhr: true

      expect(response).to have_http_status(:ok)
      expect(listed_descriptions).to eq([content.description])
    end
  end

  describe '#index for a generic client' do
    # O cliente generico (curl, fetch sem header) manda Accept curinga: como o controller so
    # declara JSON, a negociacao resolve para JSON e a lista continua sendo entregue.
    it 'lists the contents for a request that accepts any format' do
      request.accept = '*/*'

      get :index, params: { locale: 'pt-BR' }

      expect(response).to have_http_status(:ok)
      expect(listed_descriptions).to eq([content.description])
    end
  end

  def listed_descriptions
    JSON.parse(response.body)['contents'].map { |listed| listed['description'] }
  end
end
