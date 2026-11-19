# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DisciplinesController, type: :controller do
  # A resposta da action vem do index.json.jbuilder
  render_views

  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:user) { create(:user, :with_user_role_administrator) }
  let(:unity) { user.user_roles.first.unity }
  let(:school_calendar) { create(:school_calendar, unity: unity) }
  let(:classroom) do
    create(:classroom, :with_classroom_trimester_steps, unity: unity, school_calendar: school_calendar)
  end
  let(:student) { create(:student) }
  let(:teacher) { create(:teacher) }

  around(:each) do |example|
    entity.using_connection { example.run }
  end

  before do
    create(:classrooms_grade, classroom: classroom)

    sign_in(user)
    request.env['REQUEST_PATH'] = ''
    allow(controller).to receive(:current_teacher).and_return(teacher)
  end

  describe 'GET #index' do
    context 'when the conceptual exam asks the disciplines of a student without grade in the classroom' do
      # O aluno aparece na lista da turma, mas a enturmação dele não alcança nenhuma
      # série da turma: sem a série não há matriz para filtrar as disciplinas
      it 'returns an empty list instead of redirecting to root' do
        get :index, params: {
          locale: 'pt-BR',
          conceptual: true,
          classroom_id: classroom.id,
          step_id: classroom.calendar.classroom_steps.first.id,
          student_id: student.id
        }, format: :json

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)).to eq([])
      end
    end
  end
end
