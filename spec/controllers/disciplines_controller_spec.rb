# frozen_string_literal: true

require 'rails_helper'
require_relative 'support/teacher_profile_on_grouper'

RSpec.describe DisciplinesController, type: :controller do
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
    # A resposta da action vem do index.json.jbuilder
    render_views

    before do
      create(:classrooms_grade, classroom: classroom)

      sign_in(user)
      request.env['REQUEST_PATH'] = ''
      allow(controller).to receive(:current_teacher).and_return(teacher)
    end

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

  describe 'GET #index without the grouper' do
    include_context 'teacher profile on a knowledge area grouper'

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
    include_context 'teacher profile on a knowledge area grouper'

    it 'returns the real disciplines of the area when without_grouper is given' do
      get :by_classroom, params: {
        locale: 'pt-BR', classroom_id: grouped_classroom.id, without_grouper: true, format: :json
      }

      disciplines = JSON.parse(response.body)['disciplines']

      expect(disciplines.map { |discipline| discipline['table']['name'] }).to eq([real_discipline.description])
    end
  end
end
