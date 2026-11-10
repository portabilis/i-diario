require 'rails_helper'

RSpec.describe Api::TeacherClassroomActivity, type: :service do
  let(:teacher) { create(:teacher) }
  let!(:user) { create(:user, teacher: teacher) }
  let(:other_user) { create(:user) }

  around(:each) do |example|
    Entity.find_by_domain("test.host").using_connection do
      example.run
    end
  end

  def audited_by(author, &block)
    Audited.audit_class.as_user(author, &block)
  end

  def create_transfer_note(teacher:)
    create(:transfer_note, :with_teacher_discipline_classroom, teacher: teacher, classroom: classroom)
  end

  def any_activity?(classroom)
    described_class.new(teacher.id, classroom.id).any_activity?
  end

  describe '#any_activity?' do
    let(:classroom) { create(:classroom, :with_classroom_semester_steps) }

    # Registro gravado sem autor deixa audits.user_id nulo; sem usuário do professor, ele não pode contar.
    it 'returns false when the teacher has no user' do
      user.update!(teacher_id: nil)
      create_transfer_note(teacher: teacher)

      expect(any_activity?(classroom)).to be false
    end

    it 'returns false when there are no records' do
      expect(any_activity?(classroom)).to be false
    end

    context 'with a daily note' do
      let(:avaliation) do
        create(
          :avaliation,
          :with_teacher_discipline_classroom,
          classroom: classroom,
          teacher: teacher,
          school_calendar: classroom.calendar.school_calendar,
          test_date: Date.current
        )
      end

      it 'returns true when the teacher user wrote it in the classroom' do
        audited_by(user) { create(:daily_note, avaliation: avaliation) }

        expect(any_activity?(classroom)).to be true
      end

      it 'returns false when another user wrote it' do
        audited_by(other_user) { create(:daily_note, avaliation: avaliation) }

        expect(any_activity?(classroom)).to be false
      end

      it 'returns false when it belongs to another classroom' do
        audited_by(user) { create(:daily_note, avaliation: avaliation) }

        expect(any_activity?(create(:classroom))).to be false
      end
    end

    context 'with a daily frequency' do
      let(:discipline) { create(:discipline) }

      before do
        create(:teacher_discipline_classroom, classroom: classroom, discipline: discipline, teacher: teacher)
      end

      def create_daily_frequency
        create(:daily_frequency, classroom: classroom, discipline: discipline, teacher: teacher)
      end

      it 'returns true when the teacher user wrote it in the classroom' do
        audited_by(user) { create_daily_frequency }

        expect(any_activity?(classroom)).to be true
      end

      it 'returns false when another user wrote it' do
        audited_by(other_user) { create_daily_frequency }

        expect(any_activity?(classroom)).to be false
      end
    end

    context 'with a conceptual exam' do
      let(:discipline) { create(:discipline) }

      def create_conceptual_exam
        create(
          :conceptual_exam,
          :with_teacher_discipline_classroom,
          :with_student_enrollment_classroom,
          :with_one_value,
          teacher: teacher,
          discipline: discipline
        )
      end

      it 'returns true when the teacher user wrote it in the classroom' do
        exam = audited_by(user) { create_conceptual_exam }

        expect(any_activity?(exam.classroom)).to be true
      end

      it 'returns false when another user wrote it' do
        exam = audited_by(other_user) { create_conceptual_exam }

        expect(any_activity?(exam.classroom)).to be false
      end
    end

    context 'with a descriptive exam' do
      def create_descriptive_exam
        create(:descriptive_exam, :with_teacher_discipline_classroom, teacher: teacher)
      end

      it 'returns true when the teacher user wrote it in the classroom' do
        exam = audited_by(user) { create_descriptive_exam }

        expect(any_activity?(exam.classroom)).to be true
      end

      it 'returns false when another user wrote it' do
        exam = audited_by(other_user) { create_descriptive_exam }

        expect(any_activity?(exam.classroom)).to be false
      end
    end

    context 'with a recovery diary record' do
      def create_recovery_diary_record
        create(:recovery_diary_record, :with_teacher_discipline_classroom, :with_students, teacher: teacher)
      end

      it 'returns true when the teacher user wrote it in the classroom' do
        record = audited_by(user) { create_recovery_diary_record }

        expect(any_activity?(record.classroom)).to be true
      end

      it 'returns false when another user wrote it' do
        record = audited_by(other_user) { create_recovery_diary_record }

        expect(any_activity?(record.classroom)).to be false
      end
    end

    context 'with a transfer note' do
      it 'returns true when the teacher user wrote it in the classroom' do
        audited_by(user) { create_transfer_note(teacher: teacher) }

        expect(any_activity?(classroom)).to be true
      end

      it 'returns false when another user wrote it' do
        audited_by(other_user) { create_transfer_note(teacher: teacher) }

        expect(any_activity?(classroom)).to be false
      end

      it 'returns false when another teacher owns it' do
        audited_by(user) { create_transfer_note(teacher: create(:teacher)) }

        expect(any_activity?(classroom)).to be false
      end
    end

    context 'with a complementary exam' do
      def create_complementary_exam
        create(:complementary_exam, :with_teacher_discipline_classroom, teacher: teacher)
      end

      it 'returns true when the teacher user wrote it in the classroom' do
        exam = audited_by(user) { create_complementary_exam }

        expect(any_activity?(exam.classroom)).to be true
      end

      it 'returns false when another user wrote it' do
        exam = audited_by(other_user) { create_complementary_exam }

        expect(any_activity?(exam.classroom)).to be false
      end
    end
  end
end
