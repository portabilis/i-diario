require 'rails_helper'

RSpec.describe AttendanceRecordReportData, type: :service do
  let(:entity) { Entity.first || create(:entity) }
  let(:entity_configuration) { create(:entity_configuration) }
  # Nomes curtos e fixos: turma, disciplina ou professor que não cabe na coluna do cabeçalho quebra em mais
  # uma linha e muda quantos alunos cabem na página.
  let(:discipline) { create(:discipline, description: 'Arte') }
  let(:classroom) { create(:classroom, :with_classroom_semester_steps, description: '6º Ano D') }
  let(:school_calendar) { classroom.calendar.school_calendar }
  let(:year) { school_calendar.year }
  let(:teacher) { create(:teacher, name: 'Maria da Silva') }
  let(:current_user) { create(:user, teacher_id: teacher.id) }
  let(:classrooms_grade) { create(:classrooms_grade, classroom: classroom) }
  # Datas dentro da primeira etapa (semestre) do calendário da turma e anteriores à data
  # simulada no ambiente de teste.
  let(:first_date) { Date.new(year, 2, 1) }
  let(:second_date) { Date.new(year, 2, 2) }
  let(:third_date) { Date.new(year, 2, 3) }

  before do
    Entity.current = entity
    Rails.cache.clear
    GeneralConfiguration.current.update!(
      show_percentage_on_attendance_record_report: false,
      show_inactive_enrollments: false,
      do_not_send_justified_absence: false,
      allow_active_search_frequency: false,
      display_header_on_all_reports_pages: false,
      hide_no_school_events_on_attendance_record_report: false,
      show_total_absences_on_attendance_record_report: false
    )
    allow(current_user).to receive(:current_role_is_admin_or_employee?).and_return(false)
  end

  # Cria um aluno enturmado na turma e devolve o formato consumido pelo relatório.
  def enroll_student(name:, joined_at: "#{year}-01-01", left_at: '', sequence: 1, social_name: nil)
    student = create(:student, name: name, social_name: social_name)
    student_enrollment = create(:student_enrollment, student: student)
    student_enrollment_classroom = create(
      :student_enrollment_classroom,
      student_enrollment: student_enrollment,
      classrooms_grade: classrooms_grade,
      joined_at: joined_at,
      left_at: left_at,
      sequence: sequence
    )

    {
      student_enrollment: student_enrollment,
      student_enrollment_classroom: student_enrollment_classroom,
      student: student
    }
  end

  # Dias úteis a partir de uma data, já que só dias letivos aceitam lançamento de frequência.
  def school_days(count, from: Date.new(year, 1, 2))
    dates = []
    date = from

    while dates.size < count
      dates << date unless date.saturday? || date.sunday?
      date += 1
    end

    dates
  end

  def create_daily_frequency(date:, class_number: 1, period: classroom.period)
    create(
      :daily_frequency,
      classroom: classroom,
      discipline: discipline,
      school_calendar: school_calendar,
      frequency_date: date,
      class_number: class_number,
      period: period
    )
  end

  # Frequência com a presença do aluno lançada: sem nenhum lançamento a frequência não é impressa.
  def create_attended_frequency(student:, date:, class_number: 1, period: classroom.period)
    daily_frequency = create_daily_frequency(date: date, class_number: class_number, period: period)
    create(:daily_frequency_student, daily_frequency: daily_frequency, student: student, present: true)

    daily_frequency
  end

  def build_data(daily_frequencies:, enrollments:, events: [], second_teacher_signature: 'false')
    described_class.call(
      entity_configuration: entity_configuration,
      teacher: teacher,
      year: year,
      start_at: first_date.strftime('%d/%m/%Y'),
      end_at: Date.new(year, 2, 28).strftime('%d/%m/%Y'),
      daily_frequencies: DailyFrequency.where(id: daily_frequencies.map(&:id)).to_a,
      enrollment_classrooms_list: enrollments,
      events: events,
      school_calendar: school_calendar,
      second_teacher_signature: second_teacher_signature,
      current_user: current_user,
      classroom_id: classroom.id
    )
  end

  describe 'attendance markers' do
    it 'prints the presence character, absences and justified absences' do
      enrollment = enroll_student(name: 'Ana')
      present_frequency = create_daily_frequency(date: first_date)
      absent_frequency = create_daily_frequency(date: second_date)
      justified_frequency = create_daily_frequency(date: third_date, class_number: 2)

      create(:daily_frequency_student, daily_frequency: present_frequency,
                                       student: enrollment[:student], present: true)
      create(:daily_frequency_student, daily_frequency: absent_frequency,
                                       student: enrollment[:student], present: false)
      justification = create(:absence_justifications_student, student: enrollment[:student])
      create(:daily_frequency_student, daily_frequency: justified_frequency,
                                       student: enrollment[:student], present: false,
                                       absence_justification_student_id: justification.id)

      data = build_data(
        daily_frequencies: [present_frequency, absent_frequency, justified_frequency],
        enrollments: [enrollment]
      )

      row = data[:pages].first[:rows].first

      expect(row[:cells].first(3)).to eq(['.', 'F', 'FJ'])
      expect(row[:absences]).to eq(2)
      expect(row[:name]).to eq('Ana')
      expect(row[:sequence_label]).to eq('1')
      expect(data[:classes_given]).to eq(3)
    end

    it 'does not count justified absences when the configuration forbids sending them' do
      GeneralConfiguration.current.update!(do_not_send_justified_absence: true)
      enrollment = enroll_student(name: 'Ana')
      justified_frequency = create_daily_frequency(date: first_date)
      justification = create(:absence_justifications_student, student: enrollment[:student])

      create(:daily_frequency_student, daily_frequency: justified_frequency,
                                       student: enrollment[:student], present: false,
                                       absence_justification_student_id: justification.id)

      data = build_data(daily_frequencies: [justified_frequency], enrollments: [enrollment])
      row = data[:pages].first[:rows].first

      expect(row[:cells]).to eq(['FJ'])
      expect(row[:absences]).to eq(0)
    end

    it 'marks students without any record as not enrolled' do
      enrollment = enroll_student(name: 'Ana')
      other_enrollment = enroll_student(name: 'Bruno', sequence: 2)
      daily_frequency = create_daily_frequency(date: first_date)

      create(:daily_frequency_student, daily_frequency: daily_frequency,
                                       student: enrollment[:student], present: true)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment, other_enrollment])
      rows = data[:pages].first[:rows]

      expect(rows.map { |row| row[:cells] }).to eq([['.'], ['N']])
      expect(rows.map { |row| row[:absences] }).to eq([0, 0])
    end

    it 'ignores inactive records when choosing the marker' do
      enrollment = enroll_student(name: 'Ana')
      daily_frequency = create_daily_frequency(date: first_date)

      create(:daily_frequency_student, daily_frequency: daily_frequency,
                                       student: enrollment[:student], present: false, active: false)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])

      expect(data[:pages].first[:rows].first[:cells]).to eq(['N'])
    end
  end

  describe 'exempted students' do
    it 'marks the discipline as exempted on the step and keeps the absence out of the count' do
      enrollment = enroll_student(name: 'Ana')
      create(
        :student_enrollment_exempted_discipline,
        student_enrollment: enrollment[:student_enrollment],
        discipline: discipline,
        steps: '1'
      )
      daily_frequency = create_daily_frequency(date: first_date)
      create(:daily_frequency_student, daily_frequency: daily_frequency,
                                       student: enrollment[:student], present: false)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])
      row = data[:pages].first[:rows].first

      expect(row[:cells]).to eq(['D'])
      expect(row[:absences]).to eq(0)
    end
  end

  describe 'students in active search' do
    let!(:enrollment) { enroll_student(name: 'Ana') }
    let!(:daily_frequency) { create_daily_frequency(date: first_date) }

    before do
      create(:daily_frequency_student, daily_frequency: daily_frequency,
                                       student: enrollment[:student], present: false)
      create(
        :active_search,
        student_enrollment: enrollment[:student_enrollment],
        start_date: first_date - 5,
        end_date: first_date + 5
      )
    end

    it 'marks the active search and adds it to the legend' do
      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])
      page = data[:pages].first

      expect(page[:rows].first[:cells]).to eq(['BA'])
      expect(page[:rows].first[:absences]).to eq(0)
      expect(page[:legend]).to include('BA - Aluno em Busca Ativa')
    end

    it 'keeps the recorded frequency when the configuration allows it' do
      GeneralConfiguration.current.update!(allow_active_search_frequency: true)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])
      page = data[:pages].first

      expect(page[:rows].first[:cells]).to eq(['F'])
      expect(page[:rows].first[:absences]).to eq(1)
      expect(page[:legend]).to_not include('BA - Aluno em Busca Ativa')
    end
  end

  describe 'inactive enrollments' do
    before { GeneralConfiguration.current.update!(show_inactive_enrollments: true) }

    it 'marks dates outside the enrollment period and leaves missing records blank' do
      enrollment = enroll_student(
        name: 'Ana',
        joined_at: "#{year}-02-02",
        left_at: "#{year}-02-03",
        sequence: 7
      )
      # Colega presente em todas as aulas: uma frequência sem nenhum lançamento não é impressa.
      classmate = enroll_student(name: 'Bruno', sequence: 8)
      before_joining = create_daily_frequency(date: first_date)
      inside_period = create_daily_frequency(date: second_date)
      after_leaving = create_daily_frequency(date: third_date, class_number: 2)

      [before_joining, inside_period, after_leaving].each do |daily_frequency|
        create(:daily_frequency_student, daily_frequency: daily_frequency,
                                         student: classmate[:student], present: true)
      end
      create(:daily_frequency_student, daily_frequency: inside_period,
                                       student: enrollment[:student], present: true)

      data = build_data(
        daily_frequencies: [before_joining, inside_period, after_leaving],
        enrollments: [enrollment, classmate]
      )
      row = data[:pages].first[:rows].first

      expect(row[:cells]).to eq(['N', '.', 'N'])
      expect(row[:sequence_label]).to eq('7')
    end

    it 'leaves the cell blank when the student is enrolled but has no record' do
      enrollment = enroll_student(name: 'Ana', sequence: 3)
      classmate = enroll_student(name: 'Bruno', sequence: 4)
      daily_frequency = create_daily_frequency(date: first_date)

      create(:daily_frequency_student, daily_frequency: daily_frequency,
                                       student: classmate[:student], present: true)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment, classmate])
      row = data[:pages].first[:rows].first

      expect(row[:cells]).to eq([''])
      expect(row[:absences]).to eq(0)
    end
  end

  describe 'students taking dependence' do
    it 'prints them last, with their own numbering, and flags the report' do
      regular = enroll_student(name: 'Bruno', sequence: 1)
      dependent = enroll_student(name: 'Ana', sequence: 2)
      create(
        :student_enrollment_dependence,
        student_enrollment: dependent[:student_enrollment],
        discipline: discipline
      )
      daily_frequency = create_daily_frequency(date: first_date)
      [regular, dependent].each do |enrollment|
        create(:daily_frequency_student, daily_frequency: daily_frequency,
                                         student: enrollment[:student], present: true)
      end

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [regular, dependent])
      rows = data[:pages].first[:rows]

      expect(rows.map { |row| row[:name] }).to eq(%w[Bruno Ana])
      expect(rows.map { |row| row[:sequence_label] }).to eq(%w[1 1])
      expect(rows.map { |row| row[:dependence] }).to eq([false, true])
      expect(data[:any_student_with_dependence]).to eq(true)
    end
  end

  describe 'school calendar events' do
    it 'prints the event as a column and adds its description to the legend' do
      enrollment = enroll_student(name: 'Ana')
      daily_frequency = create_daily_frequency(date: first_date)
      create(:daily_frequency_student, daily_frequency: daily_frequency,
                                       student: enrollment[:student], present: true)

      event = {
        date: second_date,
        legend: 'E',
        description: 'Feriado municipal',
        type: EventTypes::EXTRA_SCHOOL_WITHOUT_FREQUENCY,
        coverage: 'by_unity'
      }

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment], events: [event])
      page = data[:pages].first

      expect(page[:class_numbers]).to eq(['1', ''])
      expect(page[:days]).to eq([first_date.day.to_s, second_date.day.to_s])
      expect(page[:rows].first[:cells]).to eq(['.', 'E'])
      expect(page[:legend]).to include('E - Feriado municipal')
    end

    it 'removes frequencies recorded on a non school day' do
      enrollment = enroll_student(name: 'Ana')
      school_day = create_daily_frequency(date: first_date)
      non_school_day = create_daily_frequency(date: second_date)
      [school_day, non_school_day].each do |daily_frequency|
        create(:daily_frequency_student, daily_frequency: daily_frequency,
                                         student: enrollment[:student], present: true)
      end

      event = {
        date: second_date,
        legend: 'F',
        description: 'Recesso',
        type: EventTypes::NO_SCHOOL,
        coverage: 'by_unity'
      }

      data = build_data(
        daily_frequencies: [school_day, non_school_day],
        enrollments: [enrollment],
        events: [event]
      )
      page = data[:pages].first

      # A frequência do dia não letivo não vira coluna, mas continua contando em "Aulas dadas".
      expect(page[:days]).to eq([first_date.day.to_s, second_date.day.to_s])
      expect(page[:rows].first[:cells]).to eq(['.', 'F'])
      expect(data[:classes_given]).to eq(2)
    end
  end

  describe 'columns order' do
    let!(:enrollment) { enroll_student(name: 'Ana') }

    def attended_frequency(date, class_number, period: classroom.period)
      create_attended_frequency(student: enrollment[:student], date: date, class_number: class_number, period: period)
    end

    def school_event(date)
      {
        date: date,
        legend: 'E',
        description: 'Evento',
        type: EventTypes::EXTRA_SCHOOL_WITHOUT_FREQUENCY,
        coverage: 'by_classroom'
      }
    end

    it 'prints the lessons of the same day in ascending order of class number' do
      # Aulas do mesmo dia lançadas fora de ordem numérica
      daily_frequencies = [7, 9, 1, 3].map { |class_number| attended_frequency(first_date, class_number) }

      data = build_data(daily_frequencies: daily_frequencies, enrollments: [enrollment])

      expect(data[:pages].first[:class_numbers]).to eq(%w[1 3 7 9])
    end

    it 'prints the lessons of a full-time classroom by period before the class number' do
      # A ordem de criação difere tanto da ordem por turno quanto da ordem só por número da aula
      daily_frequencies = [
        attended_frequency(first_date, 3, period: Periods::MATUTINAL),
        attended_frequency(first_date, 1, period: Periods::VESPERTINE),
        attended_frequency(first_date, 1, period: Periods::MATUTINAL)
      ]

      data = build_data(daily_frequencies: daily_frequencies, enrollments: [enrollment])

      expect(data[:pages].first[:class_numbers]).to eq(%w[1 3 1])
    end

    it 'prints the event after the lessons of the day' do
      daily_frequencies = [3, 1].map { |class_number| attended_frequency(first_date, class_number) }

      data = build_data(
        daily_frequencies: daily_frequencies,
        enrollments: [enrollment],
        events: [school_event(first_date)]
      )
      page = data[:pages].first

      expect(page[:class_numbers]).to eq(['1', '3', ''])
      expect(page[:rows].first[:cells]).to eq(['.', '.', 'E'])
    end

    it 'keeps every column of a day together, with the event after the lessons of its own day' do
      daily_frequencies = [
        attended_frequency(first_date, 3),
        attended_frequency(first_date, 1),
        attended_frequency(second_date, 4),
        attended_frequency(second_date, 2)
      ]

      data = build_data(
        daily_frequencies: daily_frequencies,
        enrollments: [enrollment],
        events: [school_event(first_date)]
      )
      page = data[:pages].first

      expect(page[:class_numbers]).to eq(['1', '3', '', '2', '4'])
      expect(page[:days]).to eq(
        [first_date, first_date, first_date, second_date, second_date].map { |date| date.day.to_s }
      )
    end
  end

  describe 'no-school days hiding' do
    let!(:enrollment) { enroll_student(name: 'Ana') }
    let(:no_school_event) do
      { date: second_date, legend: 'E', description: 'Feriado', type: EventTypes::NO_SCHOOL, coverage: 'by_classroom' }
    end
    let(:school_event) do
      {
        date: first_date,
        legend: 'P',
        description: 'Passeio',
        type: EventTypes::EXTRA_SCHOOL_WITHOUT_FREQUENCY,
        coverage: 'by_classroom'
      }
    end

    context 'when the configuration keeps no-school days visible' do
      it 'prints the no-school event column and its legend' do
        daily_frequency = create_attended_frequency(student: enrollment[:student], date: first_date)

        data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment], events: [no_school_event])
        page = data[:pages].first

        expect(page[:days]).to eq([first_date.day.to_s, second_date.day.to_s])
        expect(page[:rows].first[:cells]).to eq(['.', 'E'])
        expect(page[:legend]).to include('E - Feriado')
      end
    end

    context 'when the configuration hides no-school days' do
      before { GeneralConfiguration.current.update!(hide_no_school_events_on_attendance_record_report: true) }

      it 'removes the no-school day column and its legend' do
        daily_frequency = create_attended_frequency(student: enrollment[:student], date: first_date)

        data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment], events: [no_school_event])
        page = data[:pages].first

        expect(page[:days]).to eq([first_date.day.to_s])
        expect(page[:legend]).to_not include('E - Feriado')
      end

      it 'keeps school events visible' do
        daily_frequency = create_attended_frequency(student: enrollment[:student], date: first_date)

        data = build_data(
          daily_frequencies: [daily_frequency],
          enrollments: [enrollment],
          events: [no_school_event, school_event]
        )
        page = data[:pages].first

        expect(page[:days]).to eq([first_date.day.to_s, first_date.day.to_s])
        expect(page[:rows].first[:cells]).to eq(['.', 'P'])
      end

      it 'keeps the whole no-school day hidden when a frequency was recorded on it' do
        daily_frequencies = [first_date, second_date].map do |date|
          create_attended_frequency(student: enrollment[:student], date: date)
        end

        data = build_data(daily_frequencies: daily_frequencies, enrollments: [enrollment], events: [no_school_event])

        expect(data[:pages].first[:days]).to eq([first_date.day.to_s])
        expect(data[:classes_given]).to eq(2)
      end

      it 'fills the page with 40 visible columns, without counting the hidden no-school event' do
        dates = school_days(40)
        daily_frequencies = dates.map { |date| create_attended_frequency(student: enrollment[:student], date: date) }
        # Sábado dentro do período: o evento não coincide com nenhuma aula
        saturday = (dates.first..dates.last).find(&:saturday?)

        data = build_data(
          daily_frequencies: daily_frequencies,
          enrollments: [enrollment],
          events: [no_school_event.merge(date: saturday)]
        )

        expect(data[:pages].size).to eq(1)
        expect(data[:pages].first[:class_numbers].size).to eq(40)
      end
    end
  end

  describe 'students per page with social names' do
    it 'breaks the page by the height of the students with a social name, printed in two lines' do
      enrollments = 20.times.map do |index|
        enroll_student(name: "Aluno #{index}", sequence: index, social_name: "Social #{index}")
      end
      daily_frequency = create_attended_frequency(student: enrollments.first[:student], date: first_date)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: enrollments)

      # Abaixo do cabeçalho do relatório e do cabeçalho da grade sobra altura para 18 linhas de 22,5pt
      expect(data[:pages].map { |page| page[:rows].size }).to eq([18, 2])
      expect(data[:pages].map { |page| page[:footer_height] }).to eq([31.5, 31.5])
    end

    it 'leaves room for the school name that breaks in the report header' do
      classroom.unity.update!(
        name: 'ESCOLA MUNICIPAL DE ENSINO FUNDAMENTAL PROFESSORA ANA MARIA DOS SANTOS PEREIRA DE ALBUQUERQUE E SILVA'
      )
      enrollments = 20.times.map do |index|
        enroll_student(name: "Aluno #{index}", sequence: index, social_name: "Social #{index}")
      end
      daily_frequency = create_attended_frequency(student: enrollments.first[:student], date: first_date)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: enrollments)

      # O nome da escola em três linhas aumenta o cabeçalho em 15,5pt: cabem 17 linhas de 22,5pt
      expect(data[:pages].map { |page| page[:rows].size }).to eq([17, 3])
    end
  end

  describe 'pagination' do
    it 'breaks into a new page every 40 columns' do
      enrollment = enroll_student(name: 'Ana')
      daily_frequencies = school_days(41).each_with_index.map do |date, index|
        daily_frequency = create_daily_frequency(date: date, class_number: (index % 5) + 1)
        create(:daily_frequency_student, daily_frequency: daily_frequency,
                                         student: enrollment[:student], present: true)
        daily_frequency
      end

      data = build_data(daily_frequencies: daily_frequencies, enrollments: [enrollment])

      expect(data[:pages].size).to eq(2)
      expect(data[:pages].first[:rows].first[:cells].size).to eq(40)
      expect(data[:pages].second[:rows].first[:cells].size).to eq(1)
      expect(data[:pages].first[:show_classes_given]).to eq(false)
      expect(data[:pages].second[:show_classes_given]).to eq(true)
      expect(data[:pages].map { |page| page[:number] }).to eq(['Página 1 de 2', 'Página 2 de 2'])
    end

    it 'breaks into a new page every 29 students' do
      enrollments = 30.times.map { |index| enroll_student(name: "Aluno #{format('%02d', index)}", sequence: index) }
      daily_frequency = create_daily_frequency(date: first_date)
      enrollments.each do |enrollment|
        create(:daily_frequency_student, daily_frequency: daily_frequency,
                                         student: enrollment[:student], present: true)
      end

      data = build_data(daily_frequencies: [daily_frequency], enrollments: enrollments)

      expect(data[:pages].size).to eq(2)
      expect(data[:pages].first[:rows].size).to eq(29)
      expect(data[:pages].second[:rows].size).to eq(1)
    end

    it 'reduces the students by page when the second teacher signature is printed' do
      enrollments = 30.times.map { |index| enroll_student(name: "Aluno #{format('%02d', index)}", sequence: index) }
      daily_frequency = create_daily_frequency(date: first_date)
      enrollments.each do |enrollment|
        create(:daily_frequency_student, daily_frequency: daily_frequency,
                                         student: enrollment[:student], present: true)
      end

      data = build_data(
        daily_frequencies: [daily_frequency],
        enrollments: enrollments,
        second_teacher_signature: 'true'
      )

      # A segunda linha de assinatura sobe o rodapé em 24pt: cabem 28 linhas de 13,25pt
      expect(data[:pages].first[:rows].size).to eq(28)
      expect(data[:second_teacher_signature]).to eq(true)
    end

    it 'prints a page without the grid, only with the legend, for a block without students' do
      student = create(:student)
      daily_frequency = create_attended_frequency(student: student, date: first_date)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [])
      page = data[:pages].first

      expect(data[:pages].size).to eq(1)
      expect(page[:show_grid]).to eq(false)
      expect(page[:rows]).to eq([])
      expect(page[:legend]).to eq(described_class::BASE_LEGEND)
      expect(page[:show_classes_given]).to eq(false)
      expect(page[:number]).to eq('Página 1 de 1')
    end

    it 'prints a single page with only the header and the signatures when there is no column to print' do
      enrollment = enroll_student(name: 'Ana')
      # Frequência sem nenhum lançamento não vira coluna
      daily_frequency = create_daily_frequency(date: first_date)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])

      expect(data[:pages]).to eq(
        [
          {
            show_grid: false,
            show_total_absences: false,
            class_numbers: [],
            days: [],
            months: [],
            rows: [],
            legend: nil,
            show_classes_given: false,
            extra_school_events_text: nil,
            events_page_text: nil,
            footer_height: 31.5,
            show_report_header: true,
            number: 'Página 1 de 1'
          }
        ]
      )
    end
  end

  describe 'total absences' do
    def absent_frequency(student:, date:, justified: false)
      daily_frequency = create_daily_frequency(date: date)
      justification = create(:absence_justifications_student, student: student) if justified

      create(
        :daily_frequency_student,
        daily_frequency: daily_frequency,
        student: student,
        present: false,
        absence_justification_student_id: justification&.id
      )

      daily_frequency
    end

    def present_frequency(student:, date:)
      daily_frequency = create_daily_frequency(date: date)
      create(:daily_frequency_student, daily_frequency: daily_frequency, student: student, present: true)

      daily_frequency
    end

    context 'when the configuration is enabled' do
      before { GeneralConfiguration.current.update!(show_total_absences_on_attendance_record_report: true) }

      it 'sums the absences of every block on the pages of the last block' do
        enrollment = enroll_student(name: 'Ana')
        # 42 dias letivos é o que cabe entre 02/01 e a data simulada no ambiente de teste.
        daily_frequencies = school_days(42).each_with_index.map do |date, index|
          if index < 8 || index >= 40
            absent_frequency(student: enrollment[:student], date: date)
          else
            present_frequency(student: enrollment[:student], date: date)
          end
        end

        data = build_data(daily_frequencies: daily_frequencies, enrollments: [enrollment])
        first_page, last_page = data[:pages]

        expect(data[:pages].size).to eq(2)
        expect(first_page[:rows].first[:absences]).to eq(8)
        expect(first_page[:rows].first[:total_absences]).to eq(8)
        expect(last_page[:rows].first[:absences]).to eq(2)
        expect(last_page[:rows].first[:total_absences]).to eq(10)
        # O acumulado só vira coluna no último bloco.
        expect(first_page[:show_total_absences]).to eq(false)
        expect(last_page[:show_total_absences]).to eq(true)
        expect(data[:columns_count]).to eq(45)
      end

      it 'keeps justified absences out of the total when the configuration forbids sending them' do
        GeneralConfiguration.current.update!(do_not_send_justified_absence: true)
        enrollment = enroll_student(name: 'Ana')
        dates = school_days(41)
        daily_frequencies = dates.each_with_index.map do |date, index|
          if index.zero?
            absent_frequency(student: enrollment[:student], date: date, justified: true)
          elsif index == dates.size - 1
            absent_frequency(student: enrollment[:student], date: date)
          else
            present_frequency(student: enrollment[:student], date: date)
          end
        end

        data = build_data(daily_frequencies: daily_frequencies, enrollments: [enrollment])
        last_page = data[:pages].last

        # A falta justificada do primeiro bloco fica fora do acumulado; a falta comum do segundo bloco entra.
        expect(last_page[:rows].first[:absences]).to eq(1)
        expect(last_page[:rows].first[:total_absences]).to eq(1)
      end

      it 'keeps exempted and active search days out of the total' do
        enrolled = enroll_student(name: 'Ana')
        active_search_student = enroll_student(name: 'Bruno', sequence: 2)
        exempted_student = enroll_student(name: 'Carla', sequence: 3)
        create(
          :student_enrollment_exempted_discipline,
          student_enrollment: exempted_student[:student_enrollment],
          discipline: discipline,
          steps: '1'
        )

        dates = school_days(41)
        create(
          :active_search,
          student_enrollment: active_search_student[:student_enrollment],
          start_date: dates.first,
          end_date: dates.first
        )

        absent_dates = [dates.first, dates.last]
        enrollments = [enrolled, active_search_student, exempted_student]
        daily_frequencies = dates.map do |date|
          daily_frequency = create_daily_frequency(date: date)

          enrollments.each do |enrollment|
            create(:daily_frequency_student, daily_frequency: daily_frequency, student: enrollment[:student],
                                             present: !absent_dates.include?(date))
          end

          daily_frequency
        end

        data = build_data(daily_frequencies: daily_frequencies, enrollments: enrollments)
        totals = data[:pages].last[:rows].map { |row| row[:total_absences] }

        # Ana tem as duas faltas; a de Bruno no dia de busca ativa não conta; a dispensa de Carla zera a dela.
        expect(totals).to eq([2, 1, 0])
      end

      it 'prints the total on every page of the last block when the students break into pages' do
        enrollments = 30.times.map { |index| enroll_student(name: "Aluno #{format('%02d', index)}", sequence: index) }
        dates = school_days(41)
        absent_dates = [dates.first, dates.last]
        daily_frequencies = dates.map do |date|
          daily_frequency = create_daily_frequency(date: date)
          create(:daily_frequency_student, daily_frequency: daily_frequency, student: enrollments.first[:student],
                                           present: !absent_dates.include?(date))
          daily_frequency
        end

        data = build_data(daily_frequencies: daily_frequencies, enrollments: enrollments)

        expect(data[:pages].size).to eq(4)
        expect(data[:pages].map { |page| page[:show_total_absences] }).to eq([false, false, true, true])
        expect(data[:pages][2][:rows].first[:total_absences]).to eq(2)
      end

      it 'prints the total on the last block with students when the last block has nothing to print' do
        GeneralConfiguration.current.update!(hide_no_school_events_on_attendance_record_report: true)
        enrollment = enroll_student(name: 'Ana')
        dates = school_days(41)
        daily_frequencies = dates.each_with_index.map do |date, index|
          if index.zero?
            absent_frequency(student: enrollment[:student], date: date)
          else
            present_frequency(student: enrollment[:student], date: date)
          end
        end
        # A 41ª frequência cai num dia não letivo oculto: ela ocupa o segundo bloco sozinha e não gera linha.
        no_school_event = {
          date: dates.last, legend: 'E', description: 'Feriado', type: EventTypes::NO_SCHOOL, coverage: 'by_classroom'
        }

        data = build_data(daily_frequencies: daily_frequencies, enrollments: [enrollment], events: [no_school_event])
        first_page, last_page = data[:pages]

        expect(data[:pages].size).to eq(2)
        expect(last_page[:show_grid]).to eq(false)
        expect(last_page[:show_total_absences]).to eq(false)
        expect(first_page[:show_total_absences]).to eq(true)
        expect(first_page[:rows].first[:total_absences]).to eq(1)
      end

      it 'adds the total absences column to the classes given row' do
        GeneralConfiguration.current.update!(show_percentage_on_attendance_record_report: true)
        enrollment = enroll_student(name: 'Ana')
        daily_frequency = present_frequency(student: enrollment[:student], date: first_date)

        data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])

        expect(data[:columns_count]).to eq(46)
      end
    end

    context 'when the configuration is disabled' do
      it 'does not print the total absences column' do
        enrollment = enroll_student(name: 'Ana')
        daily_frequencies = school_days(41).map do |date|
          absent_frequency(student: enrollment[:student], date: date)
        end

        data = build_data(daily_frequencies: daily_frequencies, enrollments: [enrollment])

        expect(data[:pages].map { |page| page[:show_total_absences] }).to eq([false, false])
        expect(data[:columns_count]).to eq(44)
      end
    end
  end

  describe 'frequency percentage' do
    before { GeneralConfiguration.current.update!(show_percentage_on_attendance_record_report: true) }

    it 'divides absences by the counted days using integer division' do
      enrollment = enroll_student(name: 'Ana')
      daily_frequencies = 3.times.map do |index|
        create_daily_frequency(date: Date.new(year, 2, index + 1), class_number: index + 1)
      end

      create(:daily_frequency_student, daily_frequency: daily_frequencies[0],
                                       student: enrollment[:student], present: false)
      create(:daily_frequency_student, daily_frequency: daily_frequencies[1],
                                       student: enrollment[:student], present: true)
      create(:daily_frequency_student, daily_frequency: daily_frequencies[2],
                                       student: enrollment[:student], present: true)

      data = build_data(daily_frequencies: daily_frequencies, enrollments: [enrollment])

      expect(data[:show_percentage]).to eq(true)
      expect(data[:pages].first[:rows].first[:frequency_percentage]).to eq('67%')
    end

    it 'keeps students without absences out of the calculation' do
      enrollment = enroll_student(name: 'Ana')
      daily_frequency = create_daily_frequency(date: first_date)
      create(:daily_frequency_student, daily_frequency: daily_frequency,
                                       student: enrollment[:student], present: true)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])

      expect(data[:pages].first[:rows].first[:frequency_percentage]).to be_nil
    end
  end

  describe 'report header' do
    it 'prints the discipline of the frequencies' do
      enrollment = enroll_student(name: 'Ana')
      daily_frequency = create_daily_frequency(date: first_date)
      create(:daily_frequency_student, daily_frequency: daily_frequency,
                                       student: enrollment[:student], present: true)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])

      expect(data[:header][:discipline]).to eq(discipline.to_s)
      expect(data[:header][:classroom_description]).to eq(classroom.description)
      expect(data[:header][:year]).to eq(year.to_s)
      expect(data[:header][:teacher_name]).to eq(teacher.name)
      expect(data[:pages].first[:show_report_header]).to eq(true)
    end

    it 'prints "Geral" when the frequencies have no discipline' do
      enrollment = enroll_student(name: 'Ana')
      daily_frequency = create(
        :daily_frequency,
        :without_discipline,
        classroom: classroom,
        school_calendar: school_calendar,
        frequency_date: first_date,
        period: classroom.period
      )
      create(:daily_frequency_student, daily_frequency: daily_frequency,
                                       student: enrollment[:student], present: true)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])

      expect(data[:header][:discipline]).to eq('Geral')
    end

    it 'prints the header only on the first page when the configuration is disabled' do
      enrollments = 30.times.map { |index| enroll_student(name: "Aluno #{format('%02d', index)}", sequence: index) }
      daily_frequency = create_daily_frequency(date: first_date)
      enrollments.each do |enrollment|
        create(:daily_frequency_student, daily_frequency: daily_frequency,
                                         student: enrollment[:student], present: true)
      end

      data = build_data(daily_frequencies: [daily_frequency], enrollments: enrollments)

      expect(data[:pages].map { |page| page[:show_report_header] }).to eq([true, false])
    end
  end

  describe 'teaching modality markers' do
    it 'prints the hybrid and remote markers and adds each one to the legend once' do
      hybrid_enrollment = enroll_student(name: 'Ana', sequence: 1)
      remote_enrollment = enroll_student(name: 'Bruno', sequence: 2)
      daily_frequencies = [first_date, second_date].map do |date|
        create_daily_frequency(date: date).tap do |daily_frequency|
          create(:daily_frequency_student, daily_frequency: daily_frequency, student: hybrid_enrollment[:student],
                                           present: true, type_of_teaching: TypesOfTeaching::HYBRID)
          create(:daily_frequency_student, daily_frequency: daily_frequency, student: remote_enrollment[:student],
                                           present: true, type_of_teaching: TypesOfTeaching::REMOTE)
        end
      end

      page = build_data(daily_frequencies: daily_frequencies, enrollments: [hybrid_enrollment, remote_enrollment])
             .fetch(:pages).first

      expect(page[:rows].map { |row| row[:cells] }).to eq([%w[S S], %w[R R]])
      expect(page[:legend].scan('S - Modalidade semipresencial').size).to eq(1)
      expect(page[:legend].scan('R - Modalidade remota').size).to eq(1)
    end
  end

  describe 'teacher printed for administrative users' do
    let(:enrollment) { enroll_student(name: 'Ana') }
    let(:daily_frequency) { create_attended_frequency(student: enrollment[:student], date: first_date) }

    before { allow(current_user).to receive(:current_role_is_admin_or_employee?).and_return(true) }

    it 'prints the selected teacher when they teach in the classroom' do
      create(:teacher_discipline_classroom, classroom: classroom, teacher: teacher, discipline: discipline)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])

      expect(data[:header][:teacher_name]).to eq(teacher.name)
    end

    it 'prints a teacher of the classroom when the selected one does not teach there' do
      classroom_teacher = create(:teacher)
      create(:teacher_discipline_classroom, classroom: classroom, teacher: classroom_teacher, discipline: discipline)

      data = build_data(daily_frequencies: [daily_frequency], enrollments: [enrollment])

      expect(data[:header][:teacher_name]).to eq(classroom_teacher.name)
    end
  end

  describe 'extra school events notes' do
    let(:enrollments) { 3.times.map { |index| enroll_student(name: "Aluno #{index}", sequence: index) } }
    let(:daily_frequency) do
      create_daily_frequency(date: first_date).tap do |frequency|
        enrollments.each do |enrollment|
          create(:daily_frequency_student, daily_frequency: frequency, student: enrollment[:student], present: true)
        end
      end
    end
    let(:event_date) { second_date.strftime('%d/%m/%Y') }

    def stub_extra_school_event(description)
      event = build(:school_calendar_event, description: description, event_type: EventTypes::EXTRA_SCHOOL,
                                            show_in_frequency_record: true, start_date: second_date,
                                            end_date: second_date)
      allow(school_calendar).to receive(:events).and_return([event])
    end

    context 'with a full page of students' do
      let(:enrollments) { 29.times.map { |index| enroll_student(name: "Aluno #{index}", sequence: index) } }

      it 'prints the notes on the last page and keeps room for them above the legend' do
        stub_extra_school_event('Passeio')

        pages = build_data(daily_frequencies: [daily_frequency], enrollments: enrollments)[:pages]

        # Sem as observações, os 29 alunos cabem numa página com a linha de "Aulas dadas"
        expect(pages.map { |page| page[:rows].size }).to eq([28, 1])
        expect(pages.map { |page| page[:extra_school_events_text] }).to eq([nil, "Passeio: #{event_date}"])
        expect(pages.map { |page| page[:events_page_text] }).to eq([nil, nil])
        expect(pages.map { |page| page[:footer_height] }).to eq([31.5, 51.5])
      end
    end

    it 'prints long notes on a page of their own at the end of the report' do
      description = (['Atividade externa'] * 30).join(' ')
      stub_extra_school_event(description)

      pages = build_data(daily_frequencies: [daily_frequency], enrollments: enrollments)[:pages]

      expect(pages.size).to eq(2)
      expect(pages.first[:extra_school_events_text]).to eq(nil)
      expect(pages.last[:show_grid]).to eq(false)
      expect(pages.last[:events_page_text]).to eq("#{description}: #{event_date}")
      expect(pages.map { |page| page[:number] }).to eq(['Página 1 de 2', 'Página 2 de 2'])
    end
  end
end
