require 'rails_helper'

RSpec.describe RecoveryDiaryRecord, type: :model do
  let(:current_user) { create(:user) }

  subject(:recovery_diary_record) {
    build(
      :recovery_diary_record,
      :with_classroom_semester_steps,
      :with_teacher_discipline_classroom,
      :with_students
    )
  }

  describe 'attributes' do
    it { expect(subject).to respond_to(:recorded_at) }
  end

  before do
    current_user.current_classroom_id = subject.classroom_id
    current_user.current_discipline_id = subject.discipline_id
    allow(subject).to receive(:current_user).and_return(current_user)
  end

  describe 'associations' do
    it { expect(subject).to belong_to(:unity) }
    it { expect(subject).to belong_to(:classroom) }
    it { expect(subject).to belong_to(:discipline) }
    it { expect(subject).to have_many(:students).dependent(:destroy) }
    it { expect(subject).to have_one(:school_term_recovery_diary_record) }
    it { expect(subject).to have_one(:final_recovery_diary_record) }
  end

  describe 'validations' do
    it { expect(subject).to validate_presence_of(:unity) }
    it { expect(subject).to validate_presence_of(:discipline) }
    it { expect(subject).to validate_presence_of(:recorded_at) }
    it { expect(subject).to validate_school_calendar_day_of(:recorded_at) }

    it 'should require at least one student' do
      subject.save
      subject.students.each(&:mark_for_destruction)

      expect(subject).to_not be_valid
      expect(subject.errors[:students]).to include(
        'Nenhum aluno em recuperação foi encontrado a partir dos dados informados'
      )
    end
  end

  describe '#destroy' do
    let(:persisted_record) do
      create(:recovery_diary_record, :with_teacher_discipline_classroom, :with_students)
    end

    context 'when a student row is discarded' do
      before do
        persisted_record.students.first.update_column(:discarded_at, Time.current)
        persisted_record.reload
      end

      it 'destroys the recovery' do
        persisted_record.destroy

        expect(RecoveryDiaryRecord.exists?(persisted_record.id)).to be(false)
      end

      it 'destroys the discarded student rows too' do
        persisted_record.destroy

        expect(
          RecoveryDiaryRecordStudent.with_discarded.where(recovery_diary_record_id: persisted_record.id)
        ).to be_empty
      end
    end

    context 'when the student of the discarded row is discarded too' do
      before do
        discarded_row = persisted_record.students.first
        discarded_row.update_column(:discarded_at, Time.current)
        discarded_row.student.update_column(:discarded_at, Time.current)
        persisted_record.reload
      end

      it 'destroys the recovery' do
        persisted_record.destroy

        expect(RecoveryDiaryRecord.exists?(persisted_record.id)).to be(false)
      end

      it 'destroys the discarded student rows too' do
        persisted_record.destroy

        expect(
          RecoveryDiaryRecordStudent.with_discarded.where(recovery_diary_record_id: persisted_record.id)
        ).to be_empty
      end
    end
  end
end
