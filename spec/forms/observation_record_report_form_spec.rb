require 'rails_helper'

RSpec.describe ObservationRecordReportForm, type: :model do
  describe 'validations' do
    it { expect(subject).to validate_presence_of(:unity_id) }
    it { expect(subject).to validate_presence_of(:classroom_id) }
    it { expect(subject).to validate_presence_of(:start_at) }
    it do
      expect(subject).to(
        validate_date_of(:start_at)
          .is_not_in_future
      )
    end
    it { expect(subject).to validate_presence_of(:end_at) }
    it do
      expect(subject).to(
        validate_date_of(:end_at)
          .is_greater_than_or_equal_to(:start_at)
          .is_not_in_future
      )
    end

    context 'when all attributes are valid' do
      let(:teacher) { create(:teacher) }
      let(:discipline) { create(:discipline) }
      let(:classroom) do
        create(
          :classroom,
          :with_classroom_semester_steps,
          :with_teacher_discipline_classroom,
          :by_discipline,
          exam_rule: create(:exam_rule, :frequency_type_by_discipline),
          discipline: discipline,
          teacher: teacher
        )
      end
      let(:current_user) do
        create(
          :user_with_user_role,
          admin: false,
          teacher_id: teacher.id,
          current_school_year: classroom.year
        )
      end

      subject do
        described_class.new(
          teacher_id: teacher.id,
          unity_id: classroom.unity_id,
          classroom_id: classroom.id,
          discipline_id: discipline.id,
          start_at: Date.current,
          end_at: Date.current,
          current_user_id: current_user.id
        )
      end

      it 'requires observation diary records in the period' do
        expect(subject).not_to be_valid
        expect(subject.errors[:observation_diary_records]).to(
          include('Nenhum resultado foi encontrado para os dados informados')
        )
      end

      it 'is valid when there is an observation diary record in the period' do
        create(
          :observation_diary_record,
          :with_teacher_discipline_classroom,
          :with_notes,
          teacher: teacher,
          classroom: classroom,
          discipline: discipline,
          date: Date.current
        )

        expect(subject).to be_valid
      end
    end

    context 'when any attributes is invalid' do
      it 'should not require observation_diary_records to be present' do
        subject.valid?

        expect(subject.errors[:observation_diary_records]).not_to(
          include('Nenhum resultado foi encontrado para os dados informados')
        )
      end
    end
  end
end
