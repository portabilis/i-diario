require 'rails_helper'

RSpec.describe ConceptualExamsInBatchs::DestroyMultiple, type: :service do
  let(:classroom) { create(:classroom, :score_type_concept_create_rule, :with_classroom_semester_steps) }
  let(:teacher) { create(:teacher) }
  let(:discipline) { create(:discipline) }
  let(:other_discipline) { create(:discipline) }

  let!(:teacher_discipline_classroom) do
    create(
      :teacher_discipline_classroom,
      teacher: teacher,
      classroom: classroom,
      discipline: discipline,
      score_type: ScoreTypes::CONCEPT
    )
  end

  let!(:other_discipline_teacher_discipline_classroom) do
    create(
      :teacher_discipline_classroom,
      teacher: teacher,
      classroom: classroom,
      discipline: other_discipline,
      score_type: ScoreTypes::CONCEPT
    )
  end

  let!(:exam_only_discipline) { create_exam(discipline) }

  let!(:exam_both_disciplines) do
    create_exam(discipline).tap do |exam|
      create(:conceptual_exam_value, conceptual_exam: exam, discipline: other_discipline)
    end
  end

  let!(:exam_other_discipline_only) { create_exam(other_discipline) }

  subject(:service) do
    described_class.new(
      ActionController::Parameters.new(
        conceptual_exam: {
          classroom_id: classroom.id,
          step_number: exam_only_discipline.step_number,
          discipline_id: discipline.id
        }
      )
    )
  end

  def create_exam(discipline)
    create(
      :conceptual_exam,
      :with_student_enrollment_classroom,
      :with_one_value,
      classroom: classroom,
      teacher_id: teacher.id,
      student: create(:student),
      discipline: discipline
    )
  end

  describe '#call!' do
    context 'when a record in the step has no value for the discipline' do
      it 'does not raise' do
        expect { service.call! }.not_to raise_error
      end

      it 'returns true' do
        expect(service.call!).to be(true)
      end

      it 'destroys the record left without values' do
        service.call!

        expect(ConceptualExam.exists?(exam_only_discipline.id)).to be(false)
      end

      it 'destroys only the discipline value of a record with other disciplines' do
        service.call!

        expect(ConceptualExam.exists?(exam_both_disciplines.id)).to be(true)
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_both_disciplines.id).pluck(:discipline_id)
        ).to eq([other_discipline.id])
      end

      it 'keeps the record without a value for the discipline untouched' do
        service.call!

        expect(ConceptualExam.exists?(exam_other_discipline_only.id)).to be(true)
        expect(
          ConceptualExamValue.where(conceptual_exam_id: exam_other_discipline_only.id).pluck(:discipline_id)
        ).to eq([other_discipline.id])
      end

      it 'keeps a blank value of another discipline' do
        exam_both_disciplines.conceptual_exam_values
                             .find_by(discipline_id: other_discipline.id)
                             .update_column(:value, nil)

        service.call!

        expect(ConceptualExam.exists?(exam_both_disciplines.id)).to be(true)
      end

      it 'reports that values were destroyed' do
        service.call!

        expect(service.nothing_destroyed?).to be(false)
      end
    end

    context 'when the discipline has no values left in the step' do
      before do
        described_class.new(service.params).call!
      end

      it 'reports that nothing was destroyed' do
        service.call!

        expect(service.nothing_destroyed?).to be(true)
      end

      it 'keeps the values of the other discipline' do
        expect { service.call! }.not_to change(ConceptualExamValue, :count)
      end
    end

    context 'when the other discipline is destroyed afterwards' do
      subject(:other_discipline_service) do
        described_class.new(
          ActionController::Parameters.new(
            conceptual_exam: {
              classroom_id: classroom.id,
              step_number: exam_only_discipline.step_number,
              discipline_id: other_discipline.id
            }
          )
        )
      end

      before { service.call! }

      it 'destroys the record that had both disciplines' do
        expect(ConceptualExam).to exist(exam_both_disciplines.id)

        other_discipline_service.call!

        expect(ConceptualExam).not_to exist(exam_both_disciplines.id)
      end

      it 'destroys the record that only had the other discipline' do
        expect(ConceptualExam).to exist(exam_other_discipline_only.id)

        other_discipline_service.call!

        expect(ConceptualExam).not_to exist(exam_other_discipline_only.id)
      end
    end

    context 'when the step has no records' do
      before do
        ConceptualExam.where(classroom_id: classroom.id).destroy_all
      end

      it 'reports that nothing was destroyed' do
        service.call!

        expect(service.nothing_destroyed?).to be(true)
      end
    end
  end
end
