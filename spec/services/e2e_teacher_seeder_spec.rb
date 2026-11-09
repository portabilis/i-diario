require 'rails_helper'

RSpec.describe E2eTeacherSeeder, type: :service do
  let(:entity) { Entity.find_by(domain: 'test.host') }
  let(:email) { 'professor.e2e@example.com' }
  let(:password) { 'senha-do-e2e-123' }
  let(:options) do
    {
      'ENTITY_DOMAIN' => 'test.host',
      'E2E_TEACHER_EMAIL' => email,
      'E2E_USER_PASSWORD' => password
    }
  end

  around(:each) do |example|
    entity.using_connection { example.run }
  end

  describe '#seed' do
    let(:unity) { create(:unity) }
    let(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity, year: Date.current.year) }
    let(:classroom) { create(:classroom, unity: unity, school_calendar: school_calendar) }
    let(:grade) { create(:grade) }
    let!(:classroom_grade) do
      create(:classrooms_grade, classroom: classroom, grade: grade, exam_rule: create(:exam_rule, :score_type_concept))
    end
    let!(:discipline_a) { create(:discipline) }
    let!(:discipline_b) { create(:discipline) }
    let(:student) { create(:student) }
    let(:student_enrollment) { create(:student_enrollment, student: student) }

    let!(:school_calendar_discipline_grades) do
      [discipline_a, discipline_b].map do |discipline|
        create(
          :school_calendar_discipline_grade,
          school_calendar: school_calendar,
          grade: grade,
          discipline: discipline
        )
      end
    end

    let!(:student_enrollment_classroom) do
      create(
        :student_enrollment_classroom,
        classrooms_grade: classroom_grade,
        student_enrollment: student_enrollment,
        joined_at: Date.current.beginning_of_year.to_s
      )
    end

    let(:seeder) { described_class.new(options) }

    it 'creates a teacher user whose profile is valid for the conceptual classroom' do
      seeder.seed

      user = User.find_by!(email: email)

      expect(user.teacher).to be_present
      expect(user.current_classroom_id).to eq(classroom.id)
      expect(user.current_discipline_id).to eq(discipline_a.id)
      expect(user.current_school_year).to eq(classroom.year)
      expect(user.valid_password?(password)).to be(true)
      expect(current_role_form(user)).to be_valid
      expect(user.can_change?(Features::CONCEPTUAL_EXAMS)).to be(true)
      expect(user.can_change?(Features::CONCEPTUAL_EXAMS_IN_BATCHS)).to be(true)
    end

    it 'links the teacher to both disciplines with absence by discipline' do
      seeder.seed

      links = TeacherDisciplineClassroom.by_teacher_id(User.find_by!(email: email).teacher_id)
                                        .by_classroom(classroom)

      expect(links.pluck(:discipline_id)).to match_array([discipline_a.id, discipline_b.id])
      expect(links.pluck(:allow_absence_by_discipline).uniq).to eq([1])
      expect(links.all?(&:active?)).to be(true)
      expect(links.map(&:discarded_at).uniq).to eq([nil])
    end

    it 'records a conceptual exam with a value only in the second discipline' do
      seeder.seed

      exam = ConceptualExam.by_classroom_id(classroom.id).by_student_id(student.id).first

      expect(exam).to be_present
      expect(exam.conceptual_exam_values.pluck(:discipline_id)).to eq([discipline_b.id])
    end

    it 'does not duplicate records and restores the exam when run again' do
      seeder.seed

      exam = ConceptualExam.by_classroom_id(classroom.id).by_student_id(student.id).first
      exam.conceptual_exam_values.create!(
        discipline_id: discipline_a.id, value: exam.conceptual_exam_values.first.value
      )

      counts = record_counts

      seeder.seed

      expect(record_counts).to eq(counts)
      expect(exam.reload.conceptual_exam_values.pluck(:discipline_id)).to eq([discipline_b.id])
    end

    it 'keeps the password when run again, so an open session survives' do
      seeder.seed
      encrypted_password = User.find_by!(email: email).encrypted_password

      seeder.seed

      expect(User.find_by!(email: email).encrypted_password).to eq(encrypted_password)
    end

    it 'refuses to run outside development and test' do
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('production'))

      expect { seeder.seed }.to raise_error(described_class::Error)
      expect(User.find_by(email: email)).to be_nil
    end

    # A turma mais recente com regra conceitual vem primeiro na ordem do service, e sem etapa no ano
    # dela o seed precisa descartá-la e seguir para a próxima.
    context 'when the newest conceptual classroom has no step for the current date' do
      let!(:classroom_without_step) do
        classroom = create(:classroom, unity: unity, year: Date.current.year + 1)
        create(
          :classrooms_grade,
          classroom: classroom,
          grade: grade,
          exam_rule: create(:exam_rule, :score_type_concept)
        )

        classroom
      end

      it 'skips it and seeds the classroom that has step, enrollment and two disciplines' do
        expect(seeder.seed).to eq(classroom)
        expect(User.find_by!(email: email).current_classroom_id).to eq(classroom.id)
      end
    end

    def record_counts
      {
        users: User.count,
        teachers: Teacher.count,
        roles: Role.count,
        user_roles: UserRole.count,
        links: TeacherDisciplineClassroom.count,
        exams: ConceptualExam.count
      }
    end

    def current_role_form(user)
      CurrentRoleForm.new(
        current_user: user,
        current_user_role: user.current_user_role,
        current_classroom: user.current_classroom,
        current_discipline_id: user.current_discipline_id,
        current_knowledge_area_id: user.current_knowledge_area_id,
        current_unity: user.current_unity,
        current_teacher: user.current_teacher,
        current_school_year: user.current_school_year
      )
    end
  end

  describe '#seed without a conceptual classroom' do
    let(:seeder) { described_class.new(options) }

    it 'raises when no classroom has a conceptual exam rule' do
      expect { seeder.seed }.to raise_error(described_class::Error)
      expect(User.find_by(email: email)).to be_nil
    end
  end
end
