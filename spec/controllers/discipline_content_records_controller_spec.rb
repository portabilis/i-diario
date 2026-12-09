require 'rails_helper'

RSpec.describe DisciplineContentRecordsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) do
    create(
      :user_with_user_role,
      admin: false,
      teacher_id: current_teacher.id,
      current_unity_id: unity.id,
      current_school_year: classroom.year,
      current_classroom_id: classroom.id,
      current_discipline_id: discipline.id
    )
  end
  let(:unity) { create(:unity) }
  let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, opened_year: true) }
  let(:current_teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:classroom) {
    create(
      :classroom,
      :with_teacher_discipline_classroom,
      :with_classroom_trimester_steps,
      :score_type_numeric,
      unity: unity,
      teacher: current_teacher,
      discipline: discipline,
      school_calendar: school_calendar
    )
  }
  let(:content) { create(:content) }

  let(:params) {
    {
      locale: 'pt-BR',
      discipline_content_record: {
        discipline_id: discipline.id,
        content_record_attributes: {
          classroom_id: classroom.id,
          unity_id: unity.id,
          daily_activities_record: 'test',
          record_date: '2017-02-28',
          content_ids: [content.id]
        }
      }
    }
  }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  before do
    sign_in(user)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:current_teacher).and_return(current_teacher)
    allow(controller).to receive(:current_teacher_id).and_return(current_teacher.id)
    request.env['REQUEST_PATH'] = ''
  end

  describe 'GET #index' do
    context 'when the filter is a scalar value' do
      before do
        get :index, params: { locale: 'pt-BR', filter: 'abc' }
      end

      it 'renders the list without filter' do
        expect(response).to have_http_status(:ok)
        expect(assigns(:discipline_content_records)).to be_a(ActiveRecord::Relation)
      end
    end
  end

  describe 'POST #create when daily activities record is required' do
    before(:each) do
      GeneralConfiguration.current
                          .update(
                            require_daily_activities_record:
                              RequireDailyActivitiesRecordTypes::ON_DISCIPLINE_CONTENT_RECORDS
                          )
    end

    it 'not having a daily activities record fails to create and renders the new template' do
      params[:discipline_content_record][:content_record_attributes].delete(:daily_activities_record)
      post :create, params: params.merge(params)
      expect(response).to render_template(:new)
    end

    it 'having a daily activities record creates and redirects to discipline content records path' do
      post :create, params: params
      expect(response).to redirect_to(discipline_content_records_path)
    end

  end

  describe 'POST #create when daily activities record is not required' do
    before(:each) do
      GeneralConfiguration.current
                          .update(
                            require_daily_activities_record:
                              RequireDailyActivitiesRecordTypes::DOES_NOT_REQUIRE
                          )
    end

    it 'not having a daily activities record creates and redirects to discipline content records path' do
      params[:discipline_content_record][:content_record_attributes].delete(:daily_activities_record)
      post :create, params: params.merge(params)
      expect(response).to redirect_to(discipline_content_records_path)
    end

    it 'tracks the created content record with the class date' do
      allow(ProductAnalytics).to receive(:track)

      post :create, params: params

      expect(ProductAnalytics).to have_received(:track).with(
        'registro_de_conteudo_salvo',
        acao: 'criado', tipo: 'disciplina', turma_id: classroom.id, disciplina_id: discipline.id,
        data_aula: Date.new(2017, 2, 28)
      )
    end

  end

  describe 'POST #create without content record attributes' do
    before do
      GeneralConfiguration.current.update(
        require_daily_activities_record: RequireDailyActivitiesRecordTypes::DOES_NOT_REQUIRE
      )
    end

    it 'does not track a content record that was not saved' do
      allow(ProductAnalytics).to receive(:track)
      params[:discipline_content_record].delete(:content_record_attributes)

      post :create, params: params

      expect(ProductAnalytics).not_to have_received(:track).with('registro_de_conteudo_salvo', any_args)
    end

    it 'renders the new template with the content record errors' do
      params[:discipline_content_record].delete(:content_record_attributes)

      expect do
        post :create, params: params
      end.to change(DisciplineContentRecord, :count).by(0)

      expect(response).to render_template(:new)
      expect(assigns(:discipline_content_record).content_record.errors).to be_present
    end
  end

  describe 'GET #new when class number is allowed' do
    render_views

    before do
      allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
      allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')

      GeneralConfiguration.current.update(allow_class_number_on_content_records: true)
    end

    # O select2 sem o parser json mantém no input escondido o valor que veio do servidor e acrescenta
    # as aulas escolhidas a ele; o default 0 da coluna iria junto no POST como uma aula a mais.
    it 'renders the class number field without a value' do
      get :new, params: { locale: 'pt-BR' }

      field = Nokogiri::HTML(response.body).at_css('#discipline_content_record_class_number')
      expect(field['value']).to be_blank
    end
  end

  describe 'POST #create when class number is allowed' do
    before(:each) do
      GeneralConfiguration.current
                          .update(
                            require_daily_activities_record: RequireDailyActivitiesRecordTypes::DOES_NOT_REQUIRE,
                            allow_class_number_on_content_records: true
                          )
    end

    it 'renders the new template without creating records when class_number is missing' do
      expect do
        post :create, params: params
      end.to change(DisciplineContentRecord, :count).by(0)

      expect(response).to render_template(:new)
      expect(assigns(:discipline_content_record).errors[:class_number]).to be_present
    end

    it 'renders the new template without creating records when class_number is blank' do
      params[:discipline_content_record][:class_number] = ''

      expect do
        post :create, params: params
      end.to change(DisciplineContentRecord, :count).by(0)

      expect(response).to render_template(:new)
      expect(assigns(:discipline_content_record).errors[:class_number]).to be_present
    end

    it 'renders the new template without creating records when class_number and record_date are blank' do
      params[:discipline_content_record][:class_number] = ''
      params[:discipline_content_record][:content_record_attributes][:record_date] = ''

      expect do
        post :create, params: params
      end.to change(DisciplineContentRecord, :count).by(0)

      expect(response).to render_template(:new)
      expect(assigns(:discipline_content_record).errors[:class_number]).to be_present
    end

    it 'creates one record per class number and redirects' do
      params[:discipline_content_record][:class_number] = '1,2'

      expect do
        post :create, params: params
      end.to change(DisciplineContentRecord, :count).by(2)

      expect(response).to redirect_to(discipline_content_records_path)
    end

    context 'when the form is rendered again after a validation error' do
      render_views

      # O layout referencia os pacotes do webpack, que não são compilados no ambiente de teste.
      # Sem o stub a renderização estoura e o tratamento genérico de erro devolve redirecionamento.
      before do
        allow_any_instance_of(ActionView::Base).to receive(:javascript_pack_tag).and_return('')
        allow_any_instance_of(ActionView::Base).to receive(:stylesheet_pack_tag).and_return('')

        GeneralConfiguration.current.update(
          require_daily_activities_record: RequireDailyActivitiesRecordTypes::ON_DISCIPLINE_CONTENT_RECORDS
        )
      end

      it 'keeps the class number field enabled and preserves the selected class numbers' do
        params[:discipline_content_record][:class_number] = '1,2'
        params[:discipline_content_record][:content_record_attributes].delete(:daily_activities_record)

        post :create, params: params

        field = Nokogiri::HTML(response.body).at_css('#discipline_content_record_class_number')
        expect(field['disabled']).to be_nil
        expect(field['value']).to eq('1,2')
        expect(field['data-without-json-parser']).to eq('true')
      end
    end
  end

  describe 'PUT #update' do
    let(:content_record) do
      record = create(
        :content_record,
        :with_contents,
        teacher: current_teacher,
        classroom: classroom,
        record_date: '2017-02-28'
      )

      # o autosave do content_record dispara a validação de update, que exige o usuário corrente
      record.current_user = user

      record
    end

    let!(:discipline_content_record) do
      create(
        :discipline_content_record,
        content_record: content_record,
        discipline: discipline,
        teacher_id: current_teacher.id
      )
    end

    before do
      GeneralConfiguration.current.update(
        require_daily_activities_record: RequireDailyActivitiesRecordTypes::DOES_NOT_REQUIRE
      )
    end

    context 'when the content record attributes come without the id' do
      it 'updates the existing content record instead of building a new one' do
        params[:discipline_content_record][:content_record_attributes][:daily_activities_record] = 'updated'

        expect do
          put :update, params: params.merge(id: discipline_content_record.id)
        end.to change(ContentRecord, :count).by(0)

        expect(response).to redirect_to(discipline_content_records_path)
        expect(discipline_content_record.reload.content_record_id).to eq(content_record.id)
        expect(content_record.reload.daily_activities_record).to eq('updated')
      end

      it 'tracks the updated content record' do
        allow(ProductAnalytics).to receive(:track)

        put :update, params: params.merge(id: discipline_content_record.id)

        expect(ProductAnalytics).to have_received(:track).with(
          'registro_de_conteudo_salvo',
          acao: 'atualizado', tipo: 'disciplina', turma_id: classroom.id, disciplina_id: discipline.id,
          data_aula: Date.new(2017, 2, 28)
        )
      end
    end

    context 'when the content record attributes are missing' do
      it 'keeps the content record and redirects' do
        params[:discipline_content_record].delete(:content_record_attributes)

        put :update, params: params.merge(id: discipline_content_record.id)

        expect(response).to redirect_to(discipline_content_records_path)
        expect(discipline_content_record.reload.content_record_id).to eq(content_record.id)
      end
    end
  end
end
