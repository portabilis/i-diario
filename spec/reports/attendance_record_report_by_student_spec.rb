require 'rails_helper'

RSpec.describe AttendanceRecordReportByStudent, type: :report do
  let(:classroom) { create(:classroom, :score_type_numeric, :with_classroom_semester_steps) }
  let(:student) { create(:student) }
  let(:frequency_date) { Date.current.beginning_of_week - 1.week }
  let(:period) { Periods::FULL }

  before do
    daily_frequency = create(
      :daily_frequency,
      classroom: classroom,
      frequency_date: frequency_date,
      period: Periods::MATUTINAL
    )
    create(:daily_frequency_student, daily_frequency: daily_frequency, student: student, present: true)
  end

  def call_report(enrollment_classrooms_list)
    described_class.call(
      [classroom],
      enrollment_classrooms_list,
      period,
      frequency_date,
      frequency_date
    )
  end

  context 'when no classroom has daily frequencies and enrolled students in the period' do
    it 'raises the daily frequencies not found error' do
      expect { call_report([]) }.to raise_error(
        AttendanceRecordReportByStudent::DailyFrequenciesNotFoundError
      )
    end
  end

  context 'when a classroom has daily frequencies and enrolled students in the period' do
    let(:enrollment_classrooms_list) do
      [
        {
          student_id: student.id,
          student_name: student.name,
          sequence: nil,
          classroom_id: classroom.id
        }
      ]
    end

    it 'returns the students of the classroom with their frequency' do
      students_by_classrooms = call_report(enrollment_classrooms_list)

      expect(students_by_classrooms.keys).to contain_exactly(classroom.id)
      expect(students_by_classrooms[classroom.id][:students].first).to include(
        student_id: student.id,
        frequency: { student_id: student.id, percentage_frequency: 100.0 }
      )
    end
  end
end
