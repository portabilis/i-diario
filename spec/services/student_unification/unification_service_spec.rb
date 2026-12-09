require 'rails_helper'

RSpec.describe StudentUnification::UnificationService, type: :service do
  let!(:main_student) { create(:student) }
  let!(:secondary_student) { create(:student) }
  let!(:absence_justification) { create(:absence_justification) }
  let!(:absence_justifications_student) do
    create(
      :absence_justifications_student,
      student: secondary_student,
      absence_justification: absence_justification
    )
  end

  describe '#run!' do
    context 'when the student has a link to a discarded absence justification' do
      before do
        absence_justification.update_column(:discarded_at, Time.current)
      end

      it 'moves the link to the main student' do
        expect { described_class.new(main_student, [secondary_student]).run! }.not_to raise_error

        expect(absence_justifications_student.reload.student_id).to eq(main_student.id)
      end
    end
  end
end
