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
  let(:average_calculation_type) { AverageCalculationTypes::ARITHMETIC }
  let(:maximum_score) { 10 }
  let(:number_of_decimal_places) { 2 }
  let(:default_division_weight) { 1 }
  # Configuração por escola da unidade da turma no ano do calendário: o TestSettingFetcher a consulta
  # antes da configuração geral do ano. Duas casas decimais só batem com o truncamento desta.
  let!(:test_setting) do
    test_setting = build(
      :test_setting,
      :general_by_school,
      year: step.school_calendar.year,
      unities: [classroom.unity_id],
      grades: Classroom.find(classroom.id).grade_ids,
      maximum_score: maximum_score,
      number_of_decimal_places: number_of_decimal_places,
      default_division_weight: default_division_weight,
      average_calculation_type: average_calculation_type
    )
    if average_calculation_type == AverageCalculationTypes::SUM
      test_setting.tests.build(description: 'Prova', weight: 10, allow_break_up: false)
    end
    test_setting.save!
    test_setting
  end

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

  def create_complementary_exam(calculation_type, score)
    complementary_exam_setting = create(
      :complementary_exam_setting,
      calculation_type: calculation_type,
      affected_score: AffectedScoreTypes::BOTH,
      maximum_score: maximum_score,
      year: step.school_calendar.year,
      grades: Classroom.find(classroom.id).grades
    )
    complementary_exam = build(
      :complementary_exam,
      classroom: classroom,
      discipline: discipline,
      unity: classroom.unity,
      teacher_id: teacher.id,
      recorded_at: Date.new(2017, 2, 1),
      step_id: step.id,
      complementary_exam_setting: complementary_exam_setting
    )
    complementary_exam.students.first.assign_attributes(student: student, score: score)
    complementary_exam.save!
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

        expect(calculate).to eq(8.66)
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

      # A recuperação sai da consulta com o vínculo com a avaliação, mas o vínculo pode ser apagado
      # antes da leitura, quando a exclusão acontece no meio de um cálculo longo como o do relatório
      # de registro de avaliações, que calcula a média de cada aluno da turma.
      it 'ignores a recovery whose link to the avaliation no longer exists' do
        avaliation = create_note(9.0)
        recovery_diary_record_id = create_recovery(avaliation, 5.0).recovery_diary_record_id
        AvaliationRecoveryDiaryRecord.where(recovery_diary_record_id: recovery_diary_record_id).delete_all

        allow_any_instance_of(StudentNotesQuery)
          .to receive(:recovery_diary_records)
          .and_return(RecoveryDiaryRecord.where(id: recovery_diary_record_id))

        expect(calculate).to eq(9.0)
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

      context 'when an avaliation recovery score is averaged with a note without exact float representation' do
        let(:number_of_decimal_places) { 1 }

        it 'averages the notes without losing the last decimal place' do
          create_note(0.8)
          create_note(3.8)
          create_recovery(create_note(4.0), 5.0)

          expect(calculate).to eq(3.2)
        end
      end

      context 'when a complementary exam is applied to an average with an avaliation recovery score' do
        before do
          create_recovery(create_note(5.0), 7.2)
          create_note(9.0)
        end

        it 'sums the complementary exam score without losing the last decimal place' do
          create_complementary_exam(CalculationTypes::SUM, 0.2)

          expect(calculate).to eq(8.3)
        end

        it 'averages the integral complementary exam score without losing the last decimal place' do
          create_complementary_exam(CalculationTypes::INTEGRAL, 0.2)

          expect(calculate).to eq(4.15)
        end
      end
    end

    context 'when the calculation type is sum' do
      let(:average_calculation_type) { AverageCalculationTypes::SUM }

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

      context 'when an avaliation recovery score is summed with a note without exact float representation' do
        let(:maximum_score) { 30 }
        let(:number_of_decimal_places) { 1 }

        it 'sums the notes without losing the last decimal place' do
          create_recovery(create_note(0.8), 5.0)
          create_note(10.0)
          create_note(4.6)
          create_note(9.0)

          expect(calculate).to eq(28.6)
        end
      end

      context 'when the sum is divided by the division weight' do
        let(:default_division_weight) { 3 }
        let(:maximum_score) { 10 }
        let(:number_of_decimal_places) { 1 }

        it 'divides without losing the last decimal place' do
          create_note(0.5)
          create_note(2.6)
          create_recovery(create_note(4.0), 5.0)

          expect(calculate).to eq(2.7)
        end
      end
    end

    context 'when the calculation type is arithmetic and sum' do
      let(:average_calculation_type) { AverageCalculationTypes::ARITHMETIC_AND_SUM }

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

      it 'ignores a recovery whose link to the avaliation no longer exists' do
        avaliation = create_note(9.0, avaliation: create_avaliation(weight: 10))
        recovery_diary_record_id = create_recovery(avaliation, 5.0).recovery_diary_record_id
        AvaliationRecoveryDiaryRecord.where(recovery_diary_record_id: recovery_diary_record_id).delete_all

        allow_any_instance_of(StudentNotesQuery)
          .to receive(:recovery_diary_records)
          .and_return(RecoveryDiaryRecord.where(id: recovery_diary_record_id))

        expect(calculate).to eq(9.0)
      end
    end

    context 'when there is no test setting for the step' do
      # Sem a configuração por escola, o fetcher cai na configuração geral do ano, que o banco de teste
      # sempre traz; as duas saem para a etapa ficar sem configuração.
      before { TestSetting.where(year: step.school_calendar.year).destroy_all }

      it 'raises TestSettingMissingError instead of calculating the average' do
        create_note(9.0)

        expect { calculate }.to raise_error(described_class::TestSettingMissingError)
      end
    end
  end
end
