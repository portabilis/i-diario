require 'rails_helper'

RSpec.describe ExamPoster::FinalRecoveryPoster, type: :service do
  let(:current_user) { create(:user) }
  let!(:unity) { create(:unity) }
  let!(:school_calendar) { create(:school_calendar, :with_one_step, unity: unity) }
  let!(:classroom) { create(:classroom, :score_type_numeric, unity: unity) }
  let!(:recovery_diary_record) {
    recovery_diary_record = create(
      :recovery_diary_record,
      :with_teacher_discipline_classroom,
      :with_students,
      classroom: classroom,
      recorded_at: school_calendar.steps.last.start_at + 1.day,
      students_count: 2
    )

    current_user.current_classroom_id = recovery_diary_record.classroom_id
    current_user.current_discipline_id = recovery_diary_record.discipline_id
    allow(recovery_diary_record).to receive(:current_user).and_return(current_user)

    recovery_diary_record
  }
  let!(:final_recovery_diary_record) {
    create(
      :final_recovery_diary_record,
      recovery_diary_record: recovery_diary_record,
      school_calendar: school_calendar
    )
  }
  let!(:teacher_discipline_classroom) {
    create(
      :teacher_discipline_classroom,
      classroom: classroom,
      discipline: recovery_diary_record.discipline
    )
  }
  let!(:user) { create(:user, assumed_teacher_id: teacher_discipline_classroom.teacher.id) }
  let!(:exam_posting) {
    create(
      :ieducar_api_exam_posting,
      school_calendar_step: school_calendar.steps.last,
      teacher: teacher_discipline_classroom.teacher,
      author: user
    )
  }

  subject { described_class.new(exam_posting, Entity.first.id) }

  # Os alunos da recuperação precisam estar enturmados na turma na data do registro:
  # o before_save do RecoveryDiaryRecordStudent zera a nota de aluno não enturmado
  # (proteção contra lançamento para quem não está mais na turma). Em produção esses
  # alunos estão enturmados; aqui montamos a enturmação e repomos a nota.
  before do
    classrooms_grade = create(:classrooms_grade, classroom: classroom)

    recovery_diary_record.students.each do |recovery_student|
      enrollment = create(:student_enrollment, student: recovery_student.student)
      create(
        :student_enrollment_classroom,
        classrooms_grade: classrooms_grade,
        student_enrollment: enrollment,
        joined_at: recovery_diary_record.recorded_at.beginning_of_year,
        left_at: ''
      )

      recovery_student.update(score: 7.0)
    end
  end

  # Este é o formato do qual o Ieducar::SendPostWorker depende para rotear à API v2: achatado,
  # com `turma_id`, e com a recuperação final na etapa `Rc`.
  it 'builds flat requests on the final recovery step' do
    subject.post!

    expect(subject.requests).not_to be_empty

    subject.requests.each do |request|
      expect(request[:info]).to include(classroom: classroom.api_code)
      expect(request[:request]).to eq(
        etapa: 'Rc',
        turma_id: classroom.api_code,
        aluno_id: request[:info][:student],
        componente_id: recovery_diary_record.discipline.api_code,
        nota: 7.0
      )
    end
  end

  context 'with a custom rounding table for the classroom' do
    def create_rounding_table(rounded_avaliations)
      table = build(
        :custom_rounding_table,
        year: classroom.year,
        unities: [unity],
        grades: Classroom.find(classroom.id).grades,
        rounded_avaliations: rounded_avaliations
      )
      ('0'..'9').each do |label|
        table.custom_rounding_table_values.build(label: label, action: RoundingTableAction::ABOVE)
      end
      table.save!
    end

    before do
      recovery_diary_record.students.each { |recovery_student| recovery_student.update(score: 7.4) }
    end

    it 'rounds the score with the final recovery table' do
      create_rounding_table('{final_recovery}')

      subject.post!

      notes = subject.requests.map { |request| request[:request][:nota] }
      expect(notes).not_to be_empty
      expect(notes).to all(eq(8.0))
    end

    it 'does not round the score with a table of another kind of avaliation' do
      create_rounding_table('{numerical_exam}')

      subject.post!

      notes = subject.requests.map { |request| request[:request][:nota] }
      expect(notes).not_to be_empty
      expect(notes).to all(eq(7.4))
    end
  end

  context 'when student has blank score' do
    it 'does not call score_rounder for students with blank scores' do
      # Set up one student with score and one without
      recovery_diary_record.students.first.update(score: 8.5)
      recovery_diary_record.students.last.update(score: nil)
      recovery_diary_record.students.last.update(score: '')
      
      score_rounder = double(:score_rounder)
      allow(ScoreRounder).to receive(:new).and_return(score_rounder)
      allow(score_rounder).to receive(:round).with(8.5).and_return(8.5)
      
      subject.post!
      
      expect(score_rounder).to have_received(:round).with(8.5).once
      expect(score_rounder).not_to have_received(:round).with(nil)
      expect(score_rounder).not_to have_received(:round).with('')
    end
  end

  context 'when score_rounder returns nil' do
    it 'does not include nil scores in the request' do
      recovery_diary_record.students.each { |s| s.update(score: 5.5) }
      
      score_rounder = double(:score_rounder)
      allow(ScoreRounder).to receive(:new).and_return(score_rounder)
      allow(score_rounder).to receive(:round).with(5.5).and_return(nil)
      
      # Mock the worker batch to avoid errors
      allow_any_instance_of(WorkerBatch).to receive(:update_attributes!)
      
      subject.post!
      
      # Verify no requests are generated when all scores round to nil
      expect(subject.requests).to be_empty
    end
  end
end
