require 'rails_helper'

RSpec.describe Api::V2::ContentRecordsController, type: :controller do
  describe '#sync' do
    let(:teacher_discipline_classroom) {
      create(
        :teacher_discipline_classroom,
        :with_classroom_semester_steps
      )
    }

    around(:each) do |example|
      Entity.find_by(domain: 'test.host').using_connection do
        example.run
      end
    end

    before do
      User.current = create(:user, admin: true)
      request.env['REQUEST_PATH'] = '/api/v2/content_records/sync'
    end

    it 'destroys content record when content was not in the params' do
      content_record = create(
        :content_record,
        :with_contents,
        teacher: teacher_discipline_classroom.teacher,
        classroom_id: teacher_discipline_classroom.classroom_id
      )
      content_record.not_validate_columns = true

      create(
        :discipline_content_record,
        content_record: content_record,
        discipline_id: teacher_discipline_classroom.discipline_id,
        teacher_id: teacher_discipline_classroom.teacher_id
      )

      params = {
        record_date: content_record.record_date.to_s,
        classroom_id: teacher_discipline_classroom.classroom_id,
        teacher_id: teacher_discipline_classroom.teacher_id,
        discipline_id: teacher_discipline_classroom.discipline_id,
        contents: [],
        format: 'json',
        locale: 'en'
      }

      expect {
        post :sync, params: params, xhr: true
      }.to change { ContentRecord.count }.to(0)
    end

    it 'creates content' do
      content_record = create(
        :content_record,
        :with_contents,
        teacher: teacher_discipline_classroom.teacher,
        classroom_id: teacher_discipline_classroom.classroom_id
      )
      content_record.not_validate_columns = true

      create(
        :discipline_content_record,
        content_record: content_record,
        discipline_id: teacher_discipline_classroom.discipline_id,
        teacher_id: teacher_discipline_classroom.teacher_id
      )

      content1 = { id: Content.first.id }
      content2 = { description: 'algebra linear para crianças de até um ano' }

      params = {
        record_date: content_record.record_date.to_s,
        classroom_id: teacher_discipline_classroom.classroom_id,
        teacher_id: teacher_discipline_classroom.teacher_id,
        discipline_id: teacher_discipline_classroom.discipline_id,
        contents: [content1, content2],
        format: 'json',
        locale: 'en'
      }

      content_record.contents << content_record.contents.first

      request.headers['CONTENT_TYPE'] = 'application/json'
      post :sync, params: params, xhr: true

      expect(content_record.reload.contents.pluck(:description)).
        to match_array [Content.first.description, content2[:description]]
    end

    it 'tracks the synchronized content record as the user of the teacher' do
      user = create(:user, teacher: teacher_discipline_classroom.teacher)
      allow(ProductAnalytics).to receive(:track)

      post :sync, params: {
        record_date: '2017-02-28',
        classroom_id: teacher_discipline_classroom.classroom_id,
        teacher_id: teacher_discipline_classroom.teacher_id,
        discipline_id: teacher_discipline_classroom.discipline_id,
        contents: [{ description: 'conteúdo do app' }],
        format: 'json',
        locale: 'en'
      }, xhr: true

      classroom = teacher_discipline_classroom.classroom

      expect(ProductAnalytics).to have_received(:track).with(
        'registro_de_conteudo_salvo',
        user: user, unity: classroom.unity, school_year: classroom.year, acao: 'criado', tipo: 'disciplina',
        turma_id: classroom.id, disciplina_id: teacher_discipline_classroom.discipline_id,
        data_aula: Date.new(2017, 2, 28)
      )
    end
  end
end
