require 'rails_helper'

RSpec.describe AbsenceCountService, type: :service do
  let(:student) { create(:student) }
  let(:discipline) { create(:discipline) }
  let(:period) { Periods::FULL }
  let(:classroom) {
    create(
      :classroom,
      :with_classroom_semester_steps,
      period: period
    )
  }
  let(:start_date) { Date.new(classroom.year, 1, 1) }
  let(:end_date) { Date.new(classroom.year, 1, 31) }
  let(:do_not_send_justified_absence) { false }

  subject { described_class.new(do_not_send_justified_absence) }

  describe '#count' do
    context 'with general presence' do
      def count
        subject.count(student, classroom, start_date, end_date)
      end

      context 'when a student is absent in both periods' do
        it 'count as only one absence' do
          absent(create_daily_frequency(1))
          absent(create_daily_frequency(2))

          expect(count).to eq(1)
        end
      end

      context 'when a student is present in at least one period' do
        it 'does not count any absence' do
          present(create_daily_frequency(1))
          absent(create_daily_frequency(2))

          expect(count).to eq(0)
        end
      end

      context 'when a student is present in both periods' do
        it 'does not count any absence' do
          present(create_daily_frequency(1))
          present(create_daily_frequency(2))

          expect(count).to eq(0)
        end
      end

      it 'counts one absence per day' do
        absent(create_daily_frequency(1, date: Date.new(classroom.year, 1, 4)))
        absent(create_daily_frequency(1, date: Date.new(classroom.year, 1, 5)))

        expect(count).to eq(2)
      end

      it 'ignores absences outside the date range' do
        absent(create_daily_frequency(1))
        absent(create_daily_frequency(1, date: Date.new(classroom.year, 2, 6)))

        expect(count).to eq(1)
      end

      it 'ignores absences of another student' do
        absent(create_daily_frequency(1))
        absent(create_daily_frequency(1, date: Date.new(classroom.year, 1, 5)), create(:student))

        expect(count).to eq(1)
      end

      it 'ignores absences of another classroom' do
        absent(create_daily_frequency(1))
        other_classroom = create(:classroom, :with_classroom_semester_steps, period: period)
        absent(create_daily_frequency(1, date: Date.new(classroom.year, 1, 5), classroom: other_classroom))

        expect(count).to eq(1)
      end

      it 'ignores absences recorded by discipline' do
        absent(create_daily_frequency(1))
        absent(create_daily_frequency(1, discipline, 1, date: Date.new(classroom.year, 1, 5)))

        expect(count).to eq(1)
      end

      it 'ignores inactive frequencies' do
        absent(create_daily_frequency(1))
        absent(create_daily_frequency(1, date: Date.new(classroom.year, 1, 5))).update!(active: false)

        expect(count).to eq(1)
      end

      context 'with a justified absence' do
        before do
          absent(create_daily_frequency(1))
          justified = absent(create_daily_frequency(1, date: Date.new(classroom.year, 1, 5)))
          justified.update!(
            absence_justification_student_id: create(:absence_justifications_student, student: student).id
          )
        end

        it 'counts it when justified absences are sent' do
          expect(count).to eq(2)
        end

        context 'when justified absences are not sent' do
          let(:do_not_send_justified_absence) { true }

          it 'does not count it' do
            expect(count).to eq(1)
          end
        end
      end
    end

    context 'with presence by components' do
      def count
        subject.count(student, classroom, start_date, end_date, discipline)
      end

      context 'when a student is absent in both periods for the same class number' do
        it 'does count only one absence' do
          absent(create_daily_frequency(1, discipline, 1))
          absent(create_daily_frequency(2, discipline, 1))

          expect(count).to eq(1)
        end
      end

      context 'when a student is present in at least one period for the same class number' do
        it 'does not count any absence' do
          present(create_daily_frequency(1, discipline, 1))
          absent(create_daily_frequency(2, discipline, 1))

          expect(count).to eq(0)
        end
      end

      context 'when a student is present in btoth periods for the same class number' do
        it 'does not count any absence' do
          present(create_daily_frequency(1, discipline, 1))
          present(create_daily_frequency(2, discipline, 1))

          expect(count).to eq(0)
        end
      end

      it 'counts each class number of the day' do
        absent(create_daily_frequency(1, discipline, 1))
        absent(create_daily_frequency(1, discipline, 2))

        expect(count).to eq(2)
      end

      it 'ignores absences of another discipline' do
        absent(create_daily_frequency(1, discipline, 1))
        absent(create_daily_frequency(1, create(:discipline), 2))

        expect(count).to eq(1)
      end
    end

    context 'when the classroom is not full time' do
      let(:period) { Periods::MATUTINAL }

      it 'counts every absent frequency in the range' do
        absent(create_daily_frequency(1, discipline, 1))
        absent(create_daily_frequency(1, discipline, 2))
        present(create_daily_frequency(1, discipline, 3))
        absent(create_daily_frequency(1, discipline, 1, date: Date.new(classroom.year, 2, 6)))

        expect(subject.count(student, classroom, start_date, end_date, discipline)).to eq(2)
      end
    end
  end

  def create_daily_frequency(period, discipline = nil, class_number = nil, date: Date.new(classroom.year, 1, 4),
                             classroom: self.classroom)
    create(
      :daily_frequency,
      frequency_date: date,
      classroom: classroom,
      discipline: discipline,
      class_number: class_number,
      school_calendar: classroom.calendar.school_calendar,
      period: period
    )
  end

  def absent(daily_frequency, frequency_student = student)
    create(:daily_frequency_student, student: frequency_student, daily_frequency: daily_frequency, present: false)
  end

  def present(daily_frequency)
    create(:daily_frequency_student, student: student, daily_frequency: daily_frequency, present: true)
  end
end
