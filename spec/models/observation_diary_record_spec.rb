require 'rails_helper'

RSpec.describe ObservationDiaryRecord do
  let(:current_user) { create(:user) }
  let(:classroom) {
    create(
      :classroom,
      :with_classroom_semester_steps,
      :by_discipline
    )
  }

  subject {
    create(
      :observation_diary_record,
      :with_teacher_discipline_classroom,
      :with_notes,
      classroom: classroom
    )
  }

  before do
    current_user.current_classroom_id = subject.classroom_id
    current_user.current_discipline_id = subject.discipline_id
    allow(subject).to receive(:current_user).and_return(current_user)
  end

  describe 'associations' do
    it { expect(subject).to belong_to(:school_calendar) }
    it { expect(subject).to belong_to(:teacher) }
    it { expect(subject).to belong_to(:classroom) }
    it { expect(subject).to belong_to(:discipline) }
    it { expect(subject).to have_many(:notes).dependent(:destroy) }
  end

  describe 'validations' do
    it { expect(subject).to validate_presence_of(:school_calendar) }
    it { expect(subject).to validate_presence_of(:classroom) }
    it { expect(subject).to validate_presence_of(:date) }
    it { expect(subject).to validate_not_in_future_of(:date) }
    it { expect(subject).to validate_school_calendar_day_of(:date) }
    it { expect(subject).to validate_presence_of(:notes) }
    it {
      new_record = build(
        :observation_diary_record,
        :with_teacher_discipline_classroom,
        :with_notes,
        classroom: classroom
      )
      expect(new_record).to validate_presence_of(:discipline)
    }

    it 'should require unique value for date scoped to school_calendar_id, ' \
       'teacher_id, classroom_id, discipline_id' do
      observation_diary_record = build(
        :observation_diary_record,
        :with_notes,
        classroom: classroom,
        teacher: subject.teacher,
        discipline: subject.discipline
      )

      expect(observation_diary_record).to_not be_valid
      expect(observation_diary_record.errors[:date]).to include('já está em uso')
    end
  end

  describe '#destroy' do
    it 'destroys the discarded note students of a kept note' do
      note = subject.notes.first
      create(:observation_diary_record_note_student, observation_diary_record_note: note)
      discarded_note_student = create(:observation_diary_record_note_student, observation_diary_record_note: note)
      discarded_note_student.discard

      expect(subject.destroy).to be_truthy

      expect(ObservationDiaryRecord.with_discarded.exists?(subject.id)).to be false
      expect(
        ObservationDiaryRecordNoteStudent.with_discarded.where(observation_diary_record_note_id: note.id)
      ).to be_empty
    end

    it 'destroys the notes discarded with their students' do
      note = subject.notes.last
      note_student = create(:observation_diary_record_note_student, observation_diary_record_note: note)
      note_student.discard
      note.discard

      expect(subject.destroy).to be_truthy

      expect(ObservationDiaryRecord.with_discarded.exists?(subject.id)).to be false
      expect(
        ObservationDiaryRecordNote.with_discarded.where(observation_diary_record_id: subject.id)
      ).to be_empty
    end

    it 'keeps the discarded children when the date does not allow the destruction' do
      note = subject.notes.last
      note_student = create(:observation_diary_record_note_student, observation_diary_record_note: note)
      note_student.discard
      note.discard
      allow(subject).to receive(:valid_for_destruction?).and_return(false)

      expect(subject.destroy).to be false

      expect(ObservationDiaryRecord.with_discarded.exists?(subject.id)).to be true
      expect(ObservationDiaryRecordNote.with_discarded.exists?(note.id)).to be true
      expect(ObservationDiaryRecordNoteStudent.with_discarded.exists?(note_student.id)).to be true
    end
  end
end
