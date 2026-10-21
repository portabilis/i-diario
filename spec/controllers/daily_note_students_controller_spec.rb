require 'rails_helper'

RSpec.describe DailyNoteStudentsController, type: :controller do
  let(:entity) { Entity.find_by(domain: 'test.host') }

  around(:each) do |example|
    entity.using_connection do
      example.run
    end
  end

  describe 'GET #old_notes' do
    let(:user) { create(:user, :with_user_role_administrator) }
    let(:classroom) { create(:classroom, :with_classroom_semester_steps) }
    let(:other_classroom) { create(:classroom, :with_classroom_semester_steps) }
    let(:discipline) { create(:discipline) }
    let(:student) { create(:student) }

    before do
      sign_in(user)
    end

    def old_notes_request(step)
      get :old_notes, params: {
        locale: 'pt-BR',
        classroom_id: classroom.id,
        discipline_id: discipline.id,
        step_id: step.id,
        student_id: student.id,
        format: :json
      }
    end

    context 'when the step does not belong to the classroom calendar' do
      it 'returns unprocessable entity with a message' do
        old_notes_request(other_classroom.calendar.classroom_steps.first)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(JSON.parse(response.body)['error']).to eq(
          I18n.t('errors.general.step_not_in_classroom_calendar')
        )
      end
    end

    context 'when the step belongs to the classroom calendar' do
      it 'returns the old notes list' do
        old_notes_request(classroom.calendar.classroom_steps.first)

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)['old_notes']).to eq([])
      end
    end
  end
end
