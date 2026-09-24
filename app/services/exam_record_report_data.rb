# Monta os dados do relatório de registro de avaliações numéricas já paginados e prontos para a
# view HTML.
#
# O que cada célula consulta — dispensas, busca ativa, dependências, lançamentos, recuperações e
# vigência da enturmação — vem de índices montados uma única vez por emissão, e não de consultas
# dentro do laço de alunos e colunas.
class ExamRecordReportData
  include ActionView::Helpers::NumberHelper
  include StudentSituationMarkers

  # Quantidade de alunos impressos por página
  STUDENT_BY_PAGE_COUNT = 25

  # Quantidade de alunos com nome social necessária para reduzir 1 aluno por página
  SOCIAL_NAME_REDUCTION_FACTOR = 3

  # Quantidade de colunas de avaliação por bloco (o relatório quebra a página a cada bloco)
  EXAMS_BY_BLOCK_COUNT = 10

  # A tabela é sempre preenchida até este número de linhas, com linhas vazias numeradas
  MINIMUM_ROWS_COUNT = 10

  # Linhas do título da avaliação no cabeçalho de coluna. Com a página cheia (25 alunos, o
  # cabeçalho do relatório e a observação de dependência), 8 linhas é o máximo que deixa a última
  # linha de aluno acima da legenda. O limite de altura na view repete esta medida.
  EXAM_TITLE_MAX_LINES = 8

  # Largura útil do texto na coluna de avaliação de 55pt, descontados borda e padding da view
  EXAM_TITLE_WIDTH = 51.8

  BASE_LEGEND = "Legendas: #{NOT_ENROLLED} - Não enturmado, " \
                "#{EXEMPTED} - Dispensado da avaliação ou da disciplina".freeze

  def self.call(params)
    new(params).call
  end

  def initialize(params)
    @entity_configuration = params.fetch(:entity_configuration)
    @teacher = params.fetch(:teacher)
    @year = params.fetch(:year)
    @school_calendar_step = params.fetch(:school_calendar_step)
    @test_setting = params.fetch(:test_setting)
    @daily_notes = params.fetch(:daily_notes)
    @info_students = params.fetch(:info_students)
    @complementary_exams = params.fetch(:complementary_exams)
    @school_term_recoveries = params.fetch(:school_term_recoveries)
    @recovery_lowest_notes = params.fetch(:recovery_lowest_notes)
    @lowest_notes = params.fetch(:lowest_notes)

    @display_header_on_all_pages = GeneralConfiguration.current.display_header_on_all_reports_pages

    # Sinalizam a inclusão dos marcadores na legenda e valem para o relatório inteiro: um único
    # aluno em qualquer página inclui o marcador na legenda de todas.
    @active_search = false
    @any_student_with_dependence = false
  end

  def call
    calculate_student_averages_and_recovery_notes
    collect_exams

    build_indexes

    pages = build_pages

    {
      header: header,
      show_recovery_lowest_note: @recovery_lowest_notes.present?,
      legend: legend,
      any_student_with_dependence: @any_student_with_dependence,
      pages: pages
    }
  end

  private

  # -------------------------------------------------------------------------------------------
  # Cabeçalho
  # -------------------------------------------------------------------------------------------

  def header
    {
      logo_data_uri: @entity_configuration.try(:logo_base64_data_uri),
      entity_name: @entity_configuration ? @entity_configuration.entity_name : '',
      organ_name: @entity_configuration ? @entity_configuration.organ_name : '',
      unity_name: @daily_notes.first.unity.name,
      classroom_description: classroom.description,
      year: @year.to_s,
      step: @school_calendar_step.to_s,
      discipline: discipline ? discipline.description : 'Geral',
      teacher_name: @teacher.name
    }
  end

  def classroom
    @classroom ||= @daily_notes.first.classroom
  end

  def discipline
    @discipline ||= @daily_notes.first.discipline
  end

  # -------------------------------------------------------------------------------------------
  # Colunas do relatório
  # -------------------------------------------------------------------------------------------

  # A ordem das colunas é regra do relatório: cada avaliação é seguida imediatamente da sua
  # recuperação; depois entram os exames complementares (os integrais por último) e, por fim,
  # as recuperações de etapa.
  def collect_exams
    @exams = []
    @recoveries_avaliation_id = []
    @recoveries_ids = []

    preload_avaliation_recoveries

    @daily_notes.each do |daily_note|
      @exams << daily_note

      next if daily_note.avaliation.recovery_diary_record.blank?

      @exams << daily_note.avaliation.recovery_diary_record
      @recoveries_avaliation_id << daily_note.avaliation_id
      @recoveries_ids << daily_note.id
    end

    integral_complementary_exams = []

    @complementary_exams.each do |complementary_exam|
      if complementary_exam.complementary_exam_setting.integral?
        integral_complementary_exams << complementary_exam
        next
      end

      @exams << complementary_exam
    end

    @exams.concat(integral_complementary_exams)
    @exams.concat(@school_term_recoveries.to_a)
  end

  # A recuperação de cada avaliação, e a avaliação que dá nome à coluna dela, são lidas a partir
  # dos lançamentos já carregados; sem o preload cada uma custaria uma consulta por avaliação.
  def preload_avaliation_recoveries
    ActiveRecord::Associations::Preloader.new.preload(
      @daily_notes.to_a,
      avaliation: { recovery_diary_record: { avaliation_recovery_diary_record: :avaliation } }
    )
  end

  def recovery_record(record)
    record.instance_of?(::RecoveryDiaryRecord)
  end

  def complementary_exam_record(record)
    record.instance_of?(::ComplementaryExam)
  end

  def school_term_recovery_record(record)
    record.instance_of?(::SchoolTermRecoveryDiaryRecord)
  end

  # -------------------------------------------------------------------------------------------
  # Índices (substituem as consultas que rodavam dentro do laço de células)
  # -------------------------------------------------------------------------------------------

  def build_indexes
    build_avaliation_exemptions_index
    build_dependences_index
    build_active_searches_index
    build_daily_note_students_index
    build_complementary_exam_students_index
    build_recovery_diary_record_students_index
    build_enrollment_periods_index
  end

  def student_ids
    @student_ids ||= @info_students.map { |info| info[:student].id }
  end

  def student_enrollment_ids
    @student_enrollment_ids ||= @info_students.map { |info| info[:student_enrollment].id }
  end

  def avaliation_ids
    @avaliation_ids ||= (@daily_notes.map(&:avaliation_id) + @recoveries_avaliation_id).compact.uniq
  end

  def build_avaliation_exemptions_index
    @avaliation_exemptions = Set.new

    return if student_ids.empty? || avaliation_ids.empty?

    AvaliationExemption.by_student(student_ids)
                       .by_avaliation(avaliation_ids)
                       .pluck(:student_id, :avaliation_id)
                       .each { |student_id, avaliation_id| @avaliation_exemptions << [student_id, avaliation_id] }
  end

  def build_dependences_index
    @dependences = Set.new

    return if student_enrollment_ids.empty?

    StudentEnrollmentDependence.by_student_enrollment(student_enrollment_ids)
                               .pluck(:student_enrollment_id, :discipline_id)
                               .each { |enrollment_id, discipline_id| @dependences << [enrollment_id, discipline_id] }
  end

  # Reproduz `ActiveSearch#in_active_search?`, que tem duas regras distintas: uma busca encerrada
  # vale apenas dentro do intervalo lançado, enquanto uma busca em andamento não tem limite
  # superior. A regra é diferente da usada pelo registro de frequência — não reaproveitar.
  def build_active_searches_index
    @active_searches_finished = Hash.new { |hash, key| hash[key] = [] }
    @active_searches_in_progress = Hash.new { |hash, key| hash[key] = [] }

    return if student_enrollment_ids.empty?

    ActiveSearch.where(student_enrollment_id: student_enrollment_ids).each do |active_search|
      if active_search.status == ActiveSearchStatus::IN_PROGRESS
        @active_searches_in_progress[active_search.student_enrollment_id] << active_search
      else
        @active_searches_finished[active_search.student_enrollment_id] << active_search
      end
    end
  end

  def in_active_search?(student_enrollment_id, date)
    finished = @active_searches_finished[student_enrollment_id].any? do |active_search|
      active_search.start_date <= date && active_search.end_date.present? && date <= active_search.end_date
    end

    return true if finished

    @active_searches_in_progress[student_enrollment_id].any? { |active_search| active_search.start_date <= date }
  end

  # Os lançamentos já vêm pré-carregados pelo escopo `by_test_date_between` do DailyNote.
  def build_daily_note_students_index
    @daily_note_students = {}

    @daily_notes.each do |daily_note|
      daily_note.students.each do |daily_note_student|
        next unless daily_note_student.active

        @daily_note_students[[daily_note.id, daily_note_student.student_id]] ||= daily_note_student
      end
    end
  end

  def build_complementary_exam_students_index
    @complementary_exam_students = {}

    complementary_exam_ids = @complementary_exams.map(&:id)

    return if complementary_exam_ids.empty? || student_ids.empty?

    ComplementaryExamStudent.where(complementary_exam_id: complementary_exam_ids, student_id: student_ids)
                            .each do |complementary_exam_student|
      key = [complementary_exam_student.complementary_exam_id, complementary_exam_student.student_id]

      @complementary_exam_students[key] ||= complementary_exam_student
    end
  end

  # Cobre tanto as recuperações de avaliação (colunas "Rec. X") quanto as de etapa.
  def build_recovery_diary_record_students_index
    @recovery_diary_record_students = {}

    recovery_ids = @exams.select { |exam| recovery_record(exam) }.map(&:id)
    recovery_ids += @school_term_recoveries.map(&:recovery_diary_record_id)
    recovery_ids = recovery_ids.compact.uniq

    return if recovery_ids.empty? || student_ids.empty?

    RecoveryDiaryRecordStudent.where(recovery_diary_record_id: recovery_ids, student_id: student_ids)
                              .each do |recovery_student|
      key = [recovery_student.recovery_diary_record_id, recovery_student.student_id]

      @recovery_diary_record_students[key] ||= recovery_student
    end
  end

  # Vigência das enturmações do aluno na turma do relatório, com as datas convertidas uma única
  # vez. `left_at` é uma coluna de texto que guarda string vazia quando não há saída, e a data de
  # saída é limite exclusivo: no dia da saída o aluno já não está enturmado.
  def build_enrollment_periods_index
    @enrollment_periods = Hash.new { |hash, key| hash[key] = [] }

    return if student_ids.empty?

    StudentEnrollmentClassroom.by_classroom(classroom.id)
                              .by_student(student_ids)
                              .includes(student_enrollment: :student)
                              .each do |enrollment_classroom|
      student_id = enrollment_classroom.student_enrollment.try(:student_id)

      next if student_id.blank?

      @enrollment_periods[student_id] << {
        joined_at: enrollment_classroom.joined_at.to_date,
        left_at: enrollment_classroom.left_at.to_date
      }
    end
  end

  def student_enrolled_on_date?(student, date)
    return false if date.blank?

    date = date.to_date

    @enrollment_periods[student.id].any? do |period|
      period[:joined_at].present? && date >= period[:joined_at] &&
        (period[:left_at].blank? || date < period[:left_at])
    end
  end

  def exempted_avaliation?(student_id, avaliation_id)
    @avaliation_exemptions.include?([student_id, avaliation_id])
  end

  def student_has_dependence?(student_enrollment, discipline_id)
    @dependences.include?([student_enrollment.id, discipline_id])
  end

  # Dispensas da disciplina dependem apenas da etapa em que a coluna cai, então basta uma
  # consulta por etapa distinta em vez de uma por coluna.
  def exempted_from_discipline(exam)
    step_number = step_number_by_date(exam.test_date)

    @exempts_by_step ||= {}
    @exempts_by_step[step_number] ||= StudentsExemptFromDiscipline.call(
      student_enrollments: student_enrollment_ids,
      discipline: discipline,
      step: step_number
    )
  end

  def step_number_by_date(date)
    @steps_fetcher ||= StepsFetcher.new(classroom)
    @step_numbers_by_date ||= {}
    @step_numbers_by_date[date.to_date] ||= @steps_fetcher.step_by_date(date).to_number
  end

  # -------------------------------------------------------------------------------------------
  # Médias e recuperação paralela por menor nota
  # -------------------------------------------------------------------------------------------

  def calculate_student_averages_and_recovery_notes
    @averages = {}
    @recovery_lowest_note = {}

    @info_students.each do |info_students|
      student = info_students[:student]
      student_enrollment_id = info_students[:student_enrollment].id

      @averages[student_enrollment_id] = StudentAverageCalculator.new(student).calculate(
        classroom,
        discipline,
        @school_calendar_step
      )

      next if @lowest_notes.blank?

      lowest_note = @lowest_notes[student.id].to_s

      next if lowest_note.blank?

      @recovery_lowest_note[student_enrollment_id] = lowest_note
    end
  end

  # -------------------------------------------------------------------------------------------
  # Montagem das páginas
  # -------------------------------------------------------------------------------------------

  def build_pages
    sliced_exams = @exams.each_slice(EXAMS_BY_BLOCK_COUNT).to_a
    @school_term_recovery_scores = {}
    @recovery_position = 0
    pages = []

    sliced_exams.each_with_index do |exams_slice, index|
      last_block = index == sliced_exams.size - 1
      block = build_block(exams_slice, last_block)

      block[:rows].each_slice(students_by_page(block[:students])).each do |rows_slice|
        pages << {
          exam_headers: block[:exam_headers],
          empty_headers_count: block[:empty_headers_count],
          rows: rows_slice
        }
      end
    end

    pages.each_with_index do |page, index|
      page[:show_report_header] = @display_header_on_all_pages || index.zero?
      page[:number] = "Página #{index + 1} de #{pages.size}"
    end

    pages
  end

  def build_block(exams_slice, last_block)
    exam_headers = []
    students = {}

    exams_slice.each do |exam|
      exam_headers << exam_header(exam)

      build_exam_column(exam, students)
    end

    {
      exam_headers: exam_headers,
      # O preenchimento de colunas vazias não conta a coluna "Rec. geral": o bloco sempre soma 10
      # colunas de avaliação.
      empty_headers_count: EXAMS_BY_BLOCK_COUNT - exam_headers.count,
      students: students,
      rows: build_rows(students, last_block)
    }
  end

  def build_exam_column(exam, students)
    student_enrollments_exempts = exempted_from_discipline(exam)

    if recovery_record(exam)
      avaliation_id = @recoveries_avaliation_id[@recovery_position]
      daily_note_id = @recoveries_ids[@recovery_position]
      @recovery_position += 1
    elsif complementary_exam_record(exam) || school_term_recovery_record(exam)
      avaliation_id = nil
      daily_note_id = nil
    else
      avaliation_id = exam.avaliation_id
      daily_note_id = exam.id
    end

    @info_students.each do |info_students|
      student = info_students[:student]
      student_enrollment = info_students[:student_enrollment]
      student_enrollment_classroom = info_students[:student_enrollment_classroom]
      exempted_from_discipline = student_enrollments_exempts[student_enrollment.id]
      student_classroom_left_at = student_enrollment_classroom.left_at
      daily_note_student = nil
      student_note = nil

      if exempted_from_discipline || (avaliation_id.present? && exempted_avaliation?(student.id, avaliation_id))
        student_note = ExemptedDailyNoteStudent.new
      elsif in_active_search?(student_enrollment.id, exam.test_date)
        @active_search = true
        student_note = ActiveSearchDailyNoteStudent.new
      elsif avaliation_id.present?
        note_student = @daily_note_students[[daily_note_id, student.id]]
        daily_note_student = student_transferred?(note_student) if note_student.present?
        student_note = daily_note_student || NullDailyNoteStudent.new
      end

      score = nil

      if exempted_from_discipline || avaliation_id.present?
        # A dispensa da disciplina zera a média do aluno.
        @averages[student_enrollment.id] = nil if exempted_from_discipline

        score = set_student_score(exam, student, student_note, daily_note_student)
      elsif complementary_exam_record(exam)
        complementary_student = @complementary_exam_students[[exam.id, student.id]]
        score = complementary_student.present? ? complementary_student.try(:score) : NullDailyNoteStudent.new.note
      elsif school_term_recovery_record(exam)
        recovery_student = @recovery_diary_record_students[[exam.recovery_diary_record_id, student.id]]
        score = school_term_recovery_score(recovery_student, exam, student)
        @school_term_recovery_scores[student_enrollment.id] = recovery_student.try(:score)
      end

      # Aluno que já saiu da turma na data da avaliação não recebe nota.
      if score.nil? && student_classroom_left_at != '' && student_classroom_left_at.to_date <= exam.test_date
        score = set_student_score(exam, student, NullDailyNoteStudent.new, daily_note_student)
      end

      student_in_dependence = student_has_dependence?(student_enrollment, exam.discipline_id)
      @any_student_with_dependence ||= student_in_dependence

      student_row = (students[student_enrollment.id] ||= new_student_row)
      student_row[:name] = student.to_s
      student_row[:dependence] = student_row[:dependence] || student_in_dependence

      score = DEPENDENCE if student_in_dependence && score_without_note?(score)

      student_row[:scores] << localize_score(score)
      student_row[:social_name] = student.social_name
      student_row[:student_id] = student.id
    end
  end

  def new_student_row
    {
      name: nil,
      social_name: nil,
      student_id: nil,
      dependence: false,
      scores: []
    }
  end

  # Sem lançamento, a célula fica vazia para quem estava enturmado na data e recebe o marcador
  # de não enturmado para os demais.
  def school_term_recovery_score(recovery_student, exam, student)
    return recovery_student.try(:score) if recovery_student.present?
    return '' if student_enrolled_on_date?(student, exam.recorded_at)

    NullDailyNoteStudent.new.note
  end

  def set_student_score(exam, student, student_note, daily_note_student)
    recovery_note = find_recovery_note_if_needed(exam, student)
    student_note.recovery_note = recovery_note if recovery_note.present? && daily_note_student.blank?

    determine_score(student_note, exam, student)
  end

  def find_recovery_note_if_needed(exam, student)
    return nil unless recovery_record(exam)

    @recovery_diary_record_students[[exam.id, student.id]].try(&:score)
  end

  def determine_score(student_note, exam, student)
    return student_note.note unless recovery_record(exam)

    recovery_score = recovery_note_of(student_note, exam, student)

    return recovery_score if student_enrolled_on_date?(student, exam.recorded_at)

    NullDailyNoteStudent.new.note
  end

  # Nos objetos nulos, `recovery_note` devolve a nota atribuída em `set_student_score` ou o
  # próprio marcador. Num lançamento real, `DailyNoteStudent#recovery_note` consultaria a
  # recuperação da avaliação por aluno; o registro é o mesmo que já está indexado aqui.
  def recovery_note_of(student_note, exam, student)
    return student_note.recovery_note unless student_note.is_a?(DailyNoteStudent)

    @recovery_diary_record_students[[exam.id, student.id]].try(&:score)
  end

  # Nota vinda de transferência só vale quando existe valor lançado, inclusive zero: `note?` é
  # falso para 0.0, por isso a comparação explícita com zero.
  def student_transferred?(note_student)
    return note_student unless note_student.transfer_note_id

    return note_student if note_student.note? || note_student.note == 0.0 # rubocop:disable Lint/FloatComparison

    nil
  end

  def score_without_note?(score)
    score.blank? || score == NOT_ENROLLED
  end

  def localize_score(value)
    return value unless value.is_a? Numeric

    number_with_precision(value, precision: @test_setting.number_of_decimal_places || 1)
  end

  # -------------------------------------------------------------------------------------------
  # Linhas
  # -------------------------------------------------------------------------------------------

  # Alunos cursando dependência vão para o fim da lista, com numeração própria reiniciada no
  # primeiro deles. `partition` preserva a ordem original dentro de cada grupo.
  def build_rows(students, last_block)
    regular_students, dependence_students = students.partition { |_id, student| !student[:dependence] }
    ordered_students = regular_students + dependence_students

    rows = []
    sequence = 1
    sequence_reseted = false

    ordered_students.each do |student_enrollment_id, student|
      if !sequence_reseted && student[:dependence]
        sequence = 1
        sequence_reseted = true
      end

      rows << {
        sequence: sequence.to_s,
        # O nome do aluno com nome social vem em duas linhas ("<nome social>\nNome de registro:
        # <nome>"), e o relatório impresso quebra a linha nesse ponto.
        name_lines: "#{'* ' if student[:dependence]}#{student[:name]}".split("\n").map(&:strip),
        scores: student[:scores],
        empty_scores_count: EXAMS_BY_BLOCK_COUNT - student[:scores].count,
        recovery_lowest_note: @recovery_lowest_note[student_enrollment_id].to_s,
        average: last_block ? average_for(student_enrollment_id, student) : '-',
        filler: false
      }

      sequence += 1
    end

    # A tabela é sempre preenchida até 10 linhas com linhas vazias numeradas.
    while rows.count < MINIMUM_ROWS_COUNT
      rows << {
        sequence: (rows.count + 1).to_s,
        name_lines: [],
        scores: [],
        empty_scores_count: EXAMS_BY_BLOCK_COUNT,
        recovery_lowest_note: '',
        average: '',
        filler: true
      }
    end

    rows
  end

  # A média só é calculada no último bloco, quando a recuperação de etapa já foi percorrida.
  def average_for(student_enrollment_id, student)
    school_term_recovery_score = @school_term_recovery_scores[student_enrollment_id]
    recovery_score = calculate_recovery_score(student[:student_id], school_term_recovery_score) if
      school_term_recovery_score

    recovery_average = SchoolTermAverageCalculator.new(classroom).calculate(
      @averages[student_enrollment_id],
      recovery_score
    )

    average = @averages[student_enrollment_id]

    @averages[student_enrollment_id] =
      if average.present? && average < recovery_average
        ScoreRounder.new(classroom, RoundedAvaliations::SCHOOL_TERM_RECOVERY, @school_calendar_step)
                    .round(recovery_average)
      else
        recovery_average
      end

    @averages[student_enrollment_id].to_s
  end

  def calculate_recovery_score(student_id, score)
    ComplementaryExamCalculator.new(
      [AffectedScoreTypes::STEP_RECOVERY_SCORE, AffectedScoreTypes::BOTH],
      student_id,
      discipline.id,
      classroom.id,
      @school_calendar_step
    ).calculate(score)
  end

  # A redução por nome social zera a quantidade a partir de 75 alunos com nome social no bloco;
  # o piso de 1 aluno por página impede o `each_slice(0)`.
  def students_by_page(students)
    students_with_social_name = students.count { |_id, student| student[:social_name].present? }

    [STUDENT_BY_PAGE_COUNT - (students_with_social_name / SOCIAL_NAME_REDUCTION_FACTOR), 1].max
  end

  # -------------------------------------------------------------------------------------------
  # Cabeçalhos de coluna, legenda e totais
  # -------------------------------------------------------------------------------------------

  def exam_header(record)
    header = exam_header_content(record)
    header[:title] = exam_title_truncator.truncate(header[:title])

    header
  end

  def exam_title_truncator
    @exam_title_truncator ||= ColumnTitleTruncator.new(width: EXAM_TITLE_WIDTH, max_lines: EXAM_TITLE_MAX_LINES)
  end

  def exam_header_content(record)
    if recovery_record(record)
      {
        title: "Rec. #{record.avaliation_recovery_diary_record.avaliation}",
        details: [record.recorded_at.strftime('%d/%m')]
      }
    elsif complementary_exam_record(record)
      {
        title: record.complementary_exam_setting.description.to_s,
        details: [record.recorded_at.strftime('%d/%m'), record.complementary_exam_setting.maximum_score.to_s]
      }
    elsif school_term_recovery_record(record)
      {
        title: 'Recuperação da etapa',
        details: [record.recorded_at.strftime('%d/%m')]
      }
    else
      {
        title: record.avaliation.to_s,
        details: [record.test_date.strftime('%d/%m'), record.avaliation.try(:weight).to_s]
      }
    end
  end

  def legend
    legend = BASE_LEGEND.dup
    legend += ", #{ACTIVE_SEARCH} - Aluno em Busca Ativa" if @active_search
    legend += ", #{DEPENDENCE} - Aluno cursando dependência" if @any_student_with_dependence

    legend
  end
end
