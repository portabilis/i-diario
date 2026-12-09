require 'rails_helper'

RSpec.describe ObservationDiaryRecordNote do
  let(:classroom) { create(:classroom, :with_classroom_semester_steps, :by_discipline) }
  let(:observation_diary_record) {
    create(
      :observation_diary_record,
      :with_teacher_discipline_classroom,
      :with_notes,
      classroom: classroom
    )
  }

  subject { build(:observation_diary_record_note, observation_diary_record: observation_diary_record) }

  describe 'associations' do
    it { expect(subject).to belong_to(:observation_diary_record) }
    it { expect(subject).to have_many(:note_students).dependent(:destroy) }
    it { expect(subject).to have_many(:students).through(:note_students) }
  end

  describe 'validations' do
    it { expect(subject).to validate_presence_of(:observation_diary_record) }
    it { expect(subject).to validate_presence_of(:description) }
  end

  describe 'description with null bytes' do
    it 'removes the null bytes and saves the note' do
      note = build(
        :observation_diary_record_note,
        observation_diary_record: observation_diary_record,
        description: "Aluno\u0000 participou"
      )

      expect(note.save).to be true
      expect(note.reload.description).to eq('Aluno participou')
    end

    it 'is invalid when the description has only null bytes' do
      note = build(
        :observation_diary_record_note,
        observation_diary_record: observation_diary_record,
        description: "\u0000"
      )

      expect(note).not_to be_valid
      expect(note.errors[:description]).to be_present
    end
  end

  describe '#destroy' do
    it 'destroys the discarded note students along with the note' do
      note = observation_diary_record.notes.first
      kept_note_student = create(:observation_diary_record_note_student, observation_diary_record_note: note)
      discarded_note_student = create(:observation_diary_record_note_student, observation_diary_record_note: note)
      discarded_note_student.discard

      expect(note.destroy).to be_truthy

      expect(
        ObservationDiaryRecordNoteStudent.with_discarded.where(
          id: [kept_note_student.id, discarded_note_student.id]
        )
      ).to be_empty
      expect(ObservationDiaryRecordNote.with_discarded.exists?(note.id)).to be false
    end
  end
end
