require 'rails_helper'

RSpec.describe ExamRecordReportData, type: :service do
  let(:entity) { Entity.first || create(:entity) }
  let(:entity_configuration) { create(:entity_configuration) }
  let(:discipline) { create(:discipline) }
  let(:classroom) {
    create(
      :classroom,
      :with_classroom_semester_steps,
      :with_teacher_discipline_classroom,
      :score_type_numeric,
      discipline: discipline
    )
  }
  let(:school_calendar) { classroom.calendar.school_calendar }
  let(:year) { school_calendar.year }
  let(:step) { classroom.calendar.classroom_steps.first }
  let(:teacher) { Teacher.find(classroom.teacher_discipline_classrooms.first.teacher_id) }
  let(:test_setting) { create(:test_setting, number_of_decimal_places: 1) }
  let(:classrooms_grade) { classroom.classrooms_grades.first }

  before do
    Entity.current = entity
    Rails.cache.clear
    GeneralConfiguration.current.update!(
      show_school_term_recovery_in_exam_record_report: false,
      display_header_on_all_reports_pages: false
    )
  end

  # Cria um aluno enturmado na turma e devolve o formato consumido pelo relatório.
  def enroll_student(name:, social_name: nil, left_at: '')
    student = create(:student, name: name, social_name: social_name)
    student_enrollment = create(:student_enrollment, student: student)
    student_enrollment_classroom = create(
      :student_enrollment_classroom,
      student_enrollment: student_enrollment,
      classrooms_grade: classrooms_grade,
      joined_at: "#{year}-01-01",
      left_at: left_at
    )

    {
      student: student,
      student_enrollment: student_enrollment,
      student_enrollment_classroom: student_enrollment_classroom
    }
  end

  def create_daily_note(description:, test_date: Date.current)
    avaliation = create(
      :avaliation,
      school_calendar: school_calendar,
      classroom: classroom,
      discipline: discipline,
      teacher_id: teacher.id,
      description: description,
      test_date: test_date
    )

    create(:daily_note, avaliation: avaliation)
  end

  # A etapa da dispensa é derivada da data da avaliação, então não é informada aqui.
  def create_avaliation_exemption(daily_note, student)
    create(
      :avaliation_exemption,
      avaliation: daily_note.avaliation,
      student: student,
      teacher_id: teacher.id
    )
  end

  def build_data(daily_notes:, info_students:, complementary_exams: [], school_term_recoveries: [],
                 recovery_lowest_notes: false, lowest_notes: {})
    described_class.call(
      entity_configuration: entity_configuration,
      teacher: teacher,
      year: year,
      school_calendar_step: step,
      test_setting: test_setting,
      daily_notes: daily_notes,
      info_students: info_students,
      complementary_exams: complementary_exams,
      school_term_recoveries: school_term_recoveries,
      recovery_lowest_notes: recovery_lowest_notes,
      lowest_notes: lowest_notes
    )
  end

  describe 'header' do
    it 'exposes the values printed on the report header' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]

      header = build_data(daily_notes: [daily_note], info_students: info_students)[:header]

      expect(header[:entity_name]).to eq(entity_configuration.entity_name)
      expect(header[:organ_name]).to eq(entity_configuration.organ_name)
      expect(header[:classroom_description]).to eq(classroom.description)
      expect(header[:year]).to eq(year.to_s)
      expect(header[:step]).to eq(step.to_s)
      expect(header[:discipline]).to eq(discipline.description)
      expect(header[:teacher_name]).to eq(teacher.name)
    end
  end

  describe 'colunas' do
    it 'prints one column per avaliation, in the order received' do
      daily_notes = [
        create_daily_note(description: 'Prova 1'),
        create_daily_note(description: 'Prova 2')
      ]
      info_students = [enroll_student(name: 'Aluno A')]

      data = build_data(daily_notes: daily_notes, info_students: info_students)

      titles = data[:pages].first[:exam_headers].map { |exam_header| exam_header[:title] }
      expect(titles).to eq(daily_notes.map { |daily_note| daily_note.avaliation.to_s })
    end

    it 'fills the block up to ten columns' do
      daily_notes = [create_daily_note(description: 'Prova 1')]
      info_students = [enroll_student(name: 'Aluno A')]

      page = build_data(daily_notes: daily_notes, info_students: info_students)[:pages].first

      expect(page[:exam_headers].count).to eq(1)
      expect(page[:empty_headers_count]).to eq(9)
      expect(page[:rows].first[:empty_scores_count]).to eq(9)
    end

    it 'breaks into a new block every ten columns' do
      daily_notes = Array.new(11) { |index| create_daily_note(description: "Prova #{index + 1}") }
      info_students = [enroll_student(name: 'Aluno A')]

      data = build_data(daily_notes: daily_notes, info_students: info_students)

      expect(data[:pages].count).to eq(2)
      expect(data[:pages].first[:exam_headers].count).to eq(10)
      expect(data[:pages].second[:exam_headers].count).to eq(1)
    end

    it 'prints the complementary exam description, date and maximum score in the column header' do
      daily_note = create_daily_note(description: 'Prova 1')
      complementary_exam = create(
        :complementary_exam,
        classroom: classroom,
        discipline: discipline,
        teacher_id: teacher.id,
        recorded_at: Date.current
      )
      info_students = [enroll_student(name: 'Aluno A')]

      data = build_data(
        daily_notes: [daily_note],
        info_students: info_students,
        complementary_exams: [complementary_exam]
      )

      exam_header = data[:pages].first[:exam_headers].second
      expect(exam_header[:title]).to eq(complementary_exam.complementary_exam_setting.description)
      expect(exam_header[:details]).to eq(
        [
          complementary_exam.recorded_at.strftime('%d/%m'),
          complementary_exam.complementary_exam_setting.maximum_score.to_s
        ]
      )
    end
  end

  describe 'linhas' do
    it 'numbers the students in the order received' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A'), enroll_student(name: 'Aluno B')]

      rows = build_data(daily_notes: [daily_note], info_students: info_students)[:pages].first[:rows]

      expect(rows.first[:sequence]).to eq('1')
      expect(rows.first[:name_lines]).to eq(['Aluno A'])
      expect(rows.second[:sequence]).to eq('2')
      expect(rows.second[:name_lines]).to eq(['Aluno B'])
    end

    it 'fills the table up to ten rows with empty numbered rows' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A'), enroll_student(name: 'Aluno B')]

      rows = build_data(daily_notes: [daily_note], info_students: info_students)[:pages].first[:rows]

      expect(rows.count).to eq(10)
      expect(rows.last[:sequence]).to eq('10')
      expect(rows.last[:name_lines]).to eq([])
      expect(rows.last[:filler]).to eq(true)
    end

    it 'breaks the student name in two lines when there is a social name' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Maria da Silva', social_name: 'Mariana')]

      rows = build_data(daily_notes: [daily_note], info_students: info_students)[:pages].first[:rows]

      expect(rows.first[:name_lines]).to eq(['Mariana', 'Nome de registro: Maria da Silva'])
    end

    it 'prints the average only on the last block' do
      daily_notes = Array.new(11) { |index| create_daily_note(description: "Prova #{index + 1}") }
      info_students = [enroll_student(name: 'Aluno A')]

      data = build_data(daily_notes: daily_notes, info_students: info_students)

      expect(data[:pages].first[:rows].first[:average]).to eq('-')
      expect(data[:pages].second[:rows].first[:average]).to_not eq('-')
    end

    it 'marks a student without a launched score as not enrolled' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]

      rows = build_data(daily_notes: [daily_note], info_students: info_students)[:pages].first[:rows]

      expect(rows.first[:scores]).to eq([StudentSituationMarkers::NOT_ENROLLED])
    end

    it 'prints the launched score with the decimal places of the test setting' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]
      create(
        :daily_note_student,
        daily_note: daily_note,
        student: info_students.first[:student],
        note: 8.5
      )

      rows = build_data(daily_notes: [daily_note], info_students: info_students)[:pages].first[:rows]

      expect(rows.first[:scores]).to eq(['8,5'])
    end

    it 'marks a student exempted from the avaliation' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]
      create_avaliation_exemption(daily_note, info_students.first[:student])

      rows = build_data(daily_notes: [daily_note], info_students: info_students)[:pages].first[:rows]

      expect(rows.first[:scores]).to eq([StudentSituationMarkers::EXEMPTED])
    end
  end

  describe 'dependência' do
    it 'prints students in dependence at the end, with their own numbering and a marker' do
      daily_note = create_daily_note(description: 'Prova 1')
      regular_student = enroll_student(name: 'Aluno A')
      dependence_student = enroll_student(name: 'Aluno B')
      create(
        :student_enrollment_dependence,
        student_enrollment: dependence_student[:student_enrollment],
        discipline: discipline
      )

      data = build_data(daily_notes: [daily_note], info_students: [dependence_student, regular_student])
      rows = data[:pages].first[:rows]

      expect(rows.first[:name_lines]).to eq(['Aluno A'])
      expect(rows.first[:sequence]).to eq('1')
      expect(rows.second[:name_lines]).to eq(['* Aluno B'])
      expect(rows.second[:sequence]).to eq('1')
      expect(rows.second[:scores]).to eq([StudentSituationMarkers::DEPENDENCE])
      expect(data[:any_student_with_dependence]).to eq(true)
    end

    it 'keeps the launched score of a student in dependence instead of the dependence marker' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]
      create(
        :student_enrollment_dependence,
        student_enrollment: info_students.first[:student_enrollment],
        discipline: discipline
      )
      create(
        :daily_note_student,
        daily_note: daily_note,
        student: info_students.first[:student],
        note: 8.0
      )

      rows = build_data(daily_notes: [daily_note], info_students: info_students)[:pages].first[:rows]

      expect(rows.first[:scores]).to eq(['8,0'])
    end

    it 'keeps the exemption marker of a student in dependence instead of the dependence marker' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]
      create(
        :student_enrollment_dependence,
        student_enrollment: info_students.first[:student_enrollment],
        discipline: discipline
      )
      create_avaliation_exemption(daily_note, info_students.first[:student])

      rows = build_data(daily_notes: [daily_note], info_students: info_students)[:pages].first[:rows]

      expect(rows.first[:scores]).to eq([StudentSituationMarkers::EXEMPTED])
    end
  end

  describe 'legenda' do
    it 'lists only the base markers when there is no dependence nor active search' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]

      data = build_data(daily_notes: [daily_note], info_students: info_students)

      expect(data[:legend]).to eq(
        'Legendas: N - Não enturmado, D - Dispensado da avaliação ou da disciplina'
      )
    end

    it 'adds the dependence marker when there is a student in dependence' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]
      create(
        :student_enrollment_dependence,
        student_enrollment: info_students.first[:student_enrollment],
        discipline: discipline
      )

      data = build_data(daily_notes: [daily_note], info_students: info_students)

      expect(data[:legend]).to eq(
        'Legendas: N - Não enturmado, D - Dispensado da avaliação ou da disciplina, ' \
        'DP - Aluno cursando dependência'
      )
    end
  end

  describe 'paginação' do
    it 'prints the report header only on the first page by default' do
      daily_notes = Array.new(11) { |index| create_daily_note(description: "Prova #{index + 1}") }
      info_students = [enroll_student(name: 'Aluno A')]

      pages = build_data(daily_notes: daily_notes, info_students: info_students)[:pages]

      expect(pages.map { |page| page[:show_report_header] }).to eq([true, false])
    end

    it 'prints the report header on every page when the configuration asks for it' do
      GeneralConfiguration.current.update!(display_header_on_all_reports_pages: true)
      daily_notes = Array.new(11) { |index| create_daily_note(description: "Prova #{index + 1}") }
      info_students = [enroll_student(name: 'Aluno A')]

      pages = build_data(daily_notes: daily_notes, info_students: info_students)[:pages]

      expect(pages.map { |page| page[:show_report_header] }).to eq([true, true])
    end

    it 'numbers every page with the total' do
      daily_notes = Array.new(11) { |index| create_daily_note(description: "Prova #{index + 1}") }
      info_students = [enroll_student(name: 'Aluno A')]

      pages = build_data(daily_notes: daily_notes, info_students: info_students)[:pages]

      expect(pages.map { |page| page[:number] }).to eq(['Página 1 de 2', 'Página 2 de 2'])
    end

    it 'breaks the page every 25 students' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = Array.new(26) { |index| enroll_student(name: format('Aluno %02d', index)) }

      pages = build_data(daily_notes: [daily_note], info_students: info_students)[:pages]

      expect(pages.count).to eq(2)
      expect(pages.first[:rows].count).to eq(25)
      expect(pages.second[:rows].count).to eq(1)
    end

    it 'reduces one student per page for every three students with a social name' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = Array.new(3) { |index|
        enroll_student(name: format('Aluno %02d', index), social_name: format('Social %02d', index))
      }
      info_students += Array.new(22) { |index| enroll_student(name: format('Aluno 1%02d', index)) }

      pages = build_data(daily_notes: [daily_note], info_students: info_students)[:pages]

      # 25 - (3 / 3) = 24 alunos por página, com 25 alunos no total
      expect(pages.count).to eq(2)
      expect(pages.first[:rows].count).to eq(24)
      expect(pages.second[:rows].count).to eq(1)
    end
  end

  describe 'recuperação paralela por menor nota' do
    it 'exposes the column and the score of each student when there is a lowest note recovery' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]
      student_id = info_students.first[:student].id

      data = build_data(
        daily_notes: [daily_note],
        info_students: info_students,
        recovery_lowest_notes: true,
        lowest_notes: { student_id => 7.0 }
      )

      expect(data[:show_recovery_lowest_note]).to eq(true)
      expect(data[:pages].first[:rows].first[:recovery_lowest_note]).to eq('7.0')
    end

    it 'does not expose the column when there is no lowest note recovery' do
      daily_note = create_daily_note(description: 'Prova 1')
      info_students = [enroll_student(name: 'Aluno A')]

      data = build_data(daily_notes: [daily_note], info_students: info_students)

      expect(data[:show_recovery_lowest_note]).to eq(false)
      expect(data[:pages].first[:rows].first[:recovery_lowest_note]).to eq('')
    end
  end
end
