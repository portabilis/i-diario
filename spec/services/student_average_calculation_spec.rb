require 'rails_helper'

RSpec.describe StudentAverageCalculator, type: :service do
  let(:student) { create(:student) }
  let(:student_enrollment) { create(:student_enrollment, student: student) }
  let(:classroom) do
    create(
      :classroom,
      :with_classroom_semester_steps,
      :with_student_enrollment_classroom,
      student_enrollment: student_enrollment
    )
  end
  let(:discipline) { create(:discipline) }
  let(:teacher) { create(:teacher) }
  let(:step) { classroom.calendar.classroom_steps.first }
  # Configuração de avaliação geral do ano do calendário (2017), usada pelo TestSettingFetcher:
  # média aritmética, nota máxima 10 e uma casa decimal.
  let(:test_setting) { test_settings(:test_setting_c) }

  subject { described_class.new(student) }

  def calculate
    subject.calculate(classroom, discipline, step)
  end

  def create_avaliation(weight: nil, discipline: self.discipline, test_date: Date.new(2017, 2, 1))
    create(
      :avaliation,
      :with_teacher_discipline_classroom,
      teacher: teacher,
      classroom: classroom,
      discipline: discipline,
      school_calendar: classroom.calendar.school_calendar,
      test_date: test_date,
      weight: weight
    )
  end

  def create_note(note, avaliation: create_avaliation, student: self.student)
    daily_note = DailyNote.find_by(avaliation: avaliation) || create(:daily_note, avaliation: avaliation)
    create(:daily_note_student, daily_note: daily_note, student: student, note: note)
    avaliation
  end

  def exempt(avaliation)
    create(:avaliation_exemption, avaliation: avaliation, student: student, teacher_id: teacher.id)
  end

  def create_recovery(avaliation, score)
    recovery_diary_record = build(
      :recovery_diary_record,
      classroom: classroom,
      discipline: discipline,
      unity: classroom.unity,
      teacher_id: teacher.id,
      recorded_at: avaliation.test_date
    )
    recovery_diary_record.students.build(student: student, score: score)
    create(:avaliation_recovery_diary_record, avaliation: avaliation, recovery_diary_record: recovery_diary_record)
  end

  describe '#calculate' do
    context 'when the calculation type is arithmetic' do
      it 'calculates the average of the notes' do
        create_note(9.0)
        create_note(8.0)
        create_note(10.0)

        expect(calculate).to eq(9.0)
      end

      it 'truncates the average to the decimal places of the test setting' do
        create_note(9.0)
        create_note(8.0)
        create_note(9.0)

        expect(calculate).to eq(8.6)
      end

      it 'ignores notes of another discipline' do
        create_note(9.0)
        create_note(8.0)
        create_note(1.0, avaliation: create_avaliation(discipline: create(:discipline)))

        expect(calculate).to eq(8.5)
      end

      it 'ignores notes of another student' do
        create_note(9.0)
        avaliation = create_note(8.0)
        create_note(1.0, avaliation: avaliation, student: create(:student))

        expect(calculate).to eq(8.5)
      end

      it 'ignores avaliations without a note' do
        create_note(9.0)
        create_note(8.0)
        create_note(nil)

        expect(calculate).to eq(8.5)
      end

      it 'does not consider an exempted avaliation' do
        create_note(9.0)
        create_note(8.0)
        exempted = create_avaliation
        exempt(exempted)
        create_note(1.0, avaliation: exempted)

        expect(calculate).to eq(8.5)
      end

      it 'uses the avaliation recovery score when there is no daily note' do
        create_recovery(create_avaliation, 7.0)

        expect(calculate).to eq(7.0)
      end

      it 'keeps the greater of the note and the recovery score of the same avaliation' do
        avaliation = create_note(4.0)
        create_recovery(avaliation, 7.0)
        create_note(9.0)

        expect(calculate).to eq(8.0)
      end

      it 'returns nil when the student has no note in the step' do
        expect(calculate).to be_nil
      end
    end

    context 'when the calculation type is sum' do
      before do
        test_setting.tests.build(description: 'Prova', weight: 10, allow_break_up: false)
        test_setting.update!(
          average_calculation_type: AverageCalculationTypes::SUM,
          default_division_weight: 1
        )
      end

      it 'sums the notes' do
        create_note(4.0)
        create_note(3.0)

        expect(calculate).to eq(7.0)
      end

      it 'limits the sum to the maximum score' do
        create_note(9.0)
        create_note(7.0)

        expect(calculate).to eq(10.0)
      end
    end

    context 'when the calculation type is arithmetic and sum' do
      before do
        test_setting.update!(average_calculation_type: AverageCalculationTypes::ARITHMETIC_AND_SUM)
      end

      it 'divides the sum of the notes by the sum of the weights over the maximum score' do
        create_note(9.0, avaliation: create_avaliation(weight: 10))
        create_note(8.0, avaliation: create_avaliation(weight: 10))
        create_note(10.0, avaliation: create_avaliation(weight: 10))

        expect(calculate).to eq(9.0)
      end

      it 'uses the weight of each avaliation' do
        create_note(9.0, avaliation: create_avaliation(weight: 9))
        create_note(8.0, avaliation: create_avaliation(weight: 8))
        create_note(10.0, avaliation: create_avaliation(weight: 10))

        expect(calculate).to eq(10.0)
      end

      it 'does not consider the weight of an exempted avaliation' do
        create_note(9.0, avaliation: create_avaliation(weight: 10))
        create_note(8.0, avaliation: create_avaliation(weight: 10))
        exempted = create_avaliation(weight: 10)
        exempt(exempted)
        create_note(1.0, avaliation: exempted)

        expect(calculate).to eq(8.5)
      end
    end

    context 'when there is no test setting for the step' do
      before { test_setting.destroy! }

      it 'raises TestSettingMissingError instead of calculating the average' do
        create_note(9.0)

        expect { calculate }.to raise_error(described_class::TestSettingMissingError)
      end
    end
  end
end
