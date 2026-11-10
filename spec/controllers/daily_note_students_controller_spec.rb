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

    # A leitura das notas antigas exige o aluno enturmado na turma da requisição
    let!(:student_enrollment_classroom) do
      create(
        :student_enrollment_classroom,
        student_enrollment: create(:student_enrollment, student: student),
        classrooms_grade: create(:classrooms_grade, classroom: classroom)
      )
    end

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

  describe 'GET #old_notes authorization' do
    let(:unity) { create(:unity) }
    let(:school_calendar) { create(:school_calendar, unity: unity) }
    let(:classroom) do
      create(:classroom, :with_classroom_trimester_steps, unity: unity, school_calendar: school_calendar)
    end
    let(:steps) { classroom.calendar.classroom_steps }
    let(:discipline) { create(:discipline) }
    let(:teacher) { create(:teacher) }
    let(:student) { create(:student) }
    let(:student_enrollment) { create(:student_enrollment, student: student) }
    let(:classrooms_grade) { create(:classrooms_grade, classroom: classroom) }

    let!(:teacher_link) do
      create(:teacher_discipline_classroom, classroom: classroom, teacher: teacher, discipline: discipline)
    end

    let!(:student_enrollment_classroom) do
      create(
        :student_enrollment_classroom,
        student_enrollment: student_enrollment,
        classrooms_grade: classrooms_grade
      )
    end

    def teacher_user(teacher_record = teacher)
      create(:user, :with_user_role_teacher, admin: false, teacher: teacher_record).tap do |created_user|
        create(
          :role_permission,
          role: created_user.current_user_role.role,
          feature: 'transfer_notes',
          permission: Permissions::READ
        )
      end
    end

    def request_old_notes
      get :old_notes, params: {
        locale: 'pt-BR',
        classroom_id: classroom.id,
        student_id: student.id,
        discipline_id: discipline.id,
        step_id: steps[1].id
      }, format: :json
    end

    context 'when the current teacher is linked to the classroom' do
      it 'returns the notes of the student in the other classrooms' do
        sign_in(teacher_user)

        request_old_notes

        expect(response).to have_http_status(:ok)
      end
    end

    # O rescue_from Exception da ApplicationController também redireciona para a raiz, e sem
    # flash[:error]: os exemplos de negação conferem o flash para não passar quando a action
    # estoura em vez de negar
    context 'when the current teacher has no link to the classroom' do
      it 'denies the request instead of returning the notes' do
        sign_in(teacher_user(create(:teacher)))

        request_old_notes

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end
    end

    context 'when the link to the classroom was discarded' do
      it 'denies the request' do
        sign_in(teacher_user)
        teacher_link.discard

        request_old_notes

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.classroom_reach.teacher_without_link'))
      end
    end

    # As notas antigas são as do aluno em outras turmas: sem o aluno enturmado na turma
    # atual, o endereço vira leitura das notas de qualquer aluno da rede
    context 'when the student is not enrolled in the classroom' do
      it 'denies the request' do
        sign_in(teacher_user)
        student_enrollment_classroom.discard

        request_old_notes

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.default'))
      end
    end

    context 'when the role has no permission on transfer notes' do
      it 'denies the request even for a teacher linked to the classroom' do
        sign_in(create(:user, :with_user_role_teacher, admin: false, teacher: teacher))

        request_old_notes

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(I18n.t('pundit.default'))
      end
    end

    context 'when the user is an administrator' do
      it 'returns the notes of a classroom outside the session' do
        administrator = create(:user, :with_user_role_administrator, admin: false)
        create(
          :role_permission,
          role: administrator.current_user_role.role,
          feature: 'transfer_notes',
          permission: Permissions::READ
        )

        sign_in(administrator)

        request_old_notes

        expect(response).to have_http_status(:ok)
      end
    end
  end
end
