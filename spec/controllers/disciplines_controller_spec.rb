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

  def conceptual_disciplines_params(student_id)
    {
      locale: 'pt-BR',
      conceptual: true,
      classroom_id: classroom.id,
      step_id: classroom.calendar.classroom_steps.first.id,
      student_id: student_id
    }
  end

  describe 'GET #index' do
    context 'when the conceptual exam asks the disciplines of a student without grade in the classroom' do
      # O aluno não tem enturmação que alcance uma série da turma: sem a série não há
      # matriz para filtrar as disciplinas
      it 'returns an empty list instead of redirecting to root' do
        get :index, params: conceptual_disciplines_params(student.id), format: :json

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)).to eq([])
      end
    end

    context 'when the student has a grade in the classroom' do
      let(:grade) { create(:grade) }
      let(:discipline) { create(:discipline) }
      let(:classroom_grade) { create(:classrooms_grade, :score_type_concept, classroom: classroom, grade: grade) }

      before do
        user.update!(current_school_year: classroom.year)
        create(:teacher_discipline_classroom, classroom: classroom, teacher: teacher, discipline: discipline,
                                              grade: grade, year: classroom.year)
        create(:school_calendar_discipline_grade, school_calendar: school_calendar, grade: grade,
                                                  discipline: discipline)
        create(:student_enrollment_classroom, classrooms_grade: classroom_grade,
                                              student_enrollment: create(:student_enrollment, student: student))
      end

      it 'returns the disciplines of the grade' do
        get :index, params: conceptual_disciplines_params(student.id), format: :json

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body).map { |row| row['id'] }).to eq([discipline.id])
      end
    end
  end
end
