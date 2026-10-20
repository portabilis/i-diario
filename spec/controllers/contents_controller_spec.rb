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

  def listed_descriptions
    JSON.parse(response.body)['contents'].map { |listed| listed['description'] }
  end
end
