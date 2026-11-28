require 'rails_helper'

RSpec.describe ExamRecordReport, type: :report do
  context 'should be created' do
    let!(:entity_configuration){ create(:entity_configuration) }
    let!(:discipline){ create(:discipline) }
    let!(:classroom){
      create(
        :classroom,
        :with_classroom_semester_steps,
        :with_teacher_discipline_classroom,
        :with_student_enrollment_classroom,
        discipline: discipline
      )
    }
    let!(:school_calendar){ classroom.calendar.school_calendar }
    let!(:student){ classroom.student_enrollment_classrooms.first.student_enrollment.student}
    let!(:avaliation){
      create(
        :avaliation,
        school_calendar: school_calendar,
        classroom: classroom,
        discipline: discipline,
        teacher_id: classroom.teacher_discipline_classrooms.first.teacher_id,
        test_date: Date.current
      )
    }
    let!(:daily_note) { create(:daily_note, avaliation: avaliation) }
    let!(:teacher) { create(:teacher) }
    let!(:test_setting) { create(:test_setting) }
    let!(:daily_note_student) {create(:daily_note_student, daily_note: daily_note, student: student)}

    it 'successfully creates the ExamRecordReportForm' do
      daily_notes = DailyNote.all
      students = StudentEnrollment.all

      resource_params = {
        unity_id: classroom.unity_id,
        classroom_id: classroom.id,
        discipline_id: discipline.id,
        school_calendar_classroom_step_id: classroom.calendar.classroom_steps.first.id
      }

      exam_record_report_form = ExamRecordReportForm.new(resource_params)

      subject = ExamRecordReport.build(
        entity_configuration,
        teacher,
        school_calendar.year,
        exam_record_report_form.classroom_step,
        test_setting,
        exam_record_report_form.daily_notes_classroom_steps,
        exam_record_report_form.info_students,
        exam_record_report_form.complementary_exams,
        exam_record_report_form.school_term_recoveries,
        exam_record_report_form.recovery_lowest_notes?,
        exam_record_report_form.lowest_notes
      ).render

      expect(subject).to be_truthy
    end
  end

  describe '#score_without_note?' do
    subject(:report) { ExamRecordReport.new(:landscape) }

    it 'returns true when the score is blank (empty string or nil)' do
      expect(report.send(:score_without_note?, '')).to eq(true)
      expect(report.send(:score_without_note?, nil)).to eq(true)
    end

    it 'returns true when the score equals NullDailyNoteStudent#note ("N")' do
      expect(report.send(:score_without_note?, NullDailyNoteStudent.new.note)).to eq(true)
      expect(report.send(:score_without_note?, 'N')).to eq(true)
    end

    it 'returns false for a numeric note (real score is preserved)' do
      expect(report.send(:score_without_note?, 8.0)).to eq(false)
      expect(report.send(:score_without_note?, '8,0')).to eq(false)
    end

    it 'returns false for "D" — the dispensa marker is preserved, not replaced by DP' do
      expect(report.send(:score_without_note?, 'D')).to eq(false)
    end

    it 'returns false for "BA" — the busca ativa marker is preserved, not replaced by DP' do
      expect(report.send(:score_without_note?, 'BA')).to eq(false)
    end
  end

  describe '#localize_score' do
    subject(:report) { ExamRecordReport.new(:landscape) }

    it 'formats the score with one decimal place when there is no test setting' do
      expect(report.send(:localize_score, 8)).to eq('8,0')
    end

    it 'formats the score with the decimal places of the test setting' do
      report.instance_variable_set(:@test_setting, build(:test_setting, number_of_decimal_places: 2))

      expect(report.send(:localize_score, 8)).to eq('8,00')
    end

    it 'returns a non numeric score unchanged' do
      expect(report.send(:localize_score, 'N')).to eq('N')
    end
  end

  describe '#exam_description' do
    subject(:report) { ExamRecordReport.new(:landscape) }

    it 'describes the recovery column with the avaliation description' do
      record = RecoveryDiaryRecord.new(recorded_at: Date.new(2026, 3, 10))
      record.build_avaliation_recovery_diary_record(avaliation: Avaliation.new(description: 'Prova 1'))

      expect(report.send(:exam_description, record)).to eq("Rec. Prova 1\n<font size='7'>10/03</font>")
    end

    it 'describes the recovery column when its link to the avaliation no longer exists' do
      record = RecoveryDiaryRecord.new(recorded_at: Date.new(2026, 3, 10))

      expect(report.send(:exam_description, record)).to eq("Rec. \n<font size='7'>10/03</font>")
    end
  end

  describe '#set_student_score' do
    subject(:report) { ExamRecordReport.new(:landscape) }

    let(:recovery) { RecoveryDiaryRecord.new(recorded_at: Date.new(2026, 3, 10)) }
    let(:note_student) do
      DailyNoteStudent.new(note: 7.0, daily_note: DailyNote.new(avaliation: Avaliation.new))
    end

    before { allow(report).to receive(:student_enrolled_on_date?).and_return(true) }

    it 'keeps the recovery score of the student in the recovery column' do
      recovery.build_avaliation_recovery_diary_record(avaliation: Avaliation.new(description: 'Prova 1'))
      allow(note_student).to receive(:recovery_note).and_return(8.5)

      expect(report.send(:set_student_score, recovery, Student.new, note_student, note_student)).to eq(8.5)
    end

    it 'leaves the recovery column without score when its link to the avaliation no longer exists' do
      expect(report.send(:set_student_score, recovery, Student.new, note_student, note_student)).to be_nil
    end
  end
end
