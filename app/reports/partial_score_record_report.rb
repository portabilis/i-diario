require 'action_view'

class PartialScoreRecordReport < BaseReport
  include ActionView::Helpers::NumberHelper
  include StudentSituationMarkers

  DISCIPLINE_COLUMN_WIDTH = 156
  ABSENCES_COLUMN_WIDTH = 49
  # padding horizontal das células de nota ([4, 4, 4, 4]) e do cabeçalho "Nota" ([2, 2, 4, 4])
  SCORE_CELL_HORIZONTAL_PADDING = 8
  SCORE_HEADER_HORIZONTAL_PADDING = 6
  # sem test setting na etapa, a largura da nota é medida pela escala de 0 a 10
  FALLBACK_MAXIMUM_SCORE = 10

  def self.build(entity_configuration, year, school_calendar_step, students, unity, classroom, test_setting)
    report = new
    if score_columns_count(unity, classroom, school_calendar_step) > report.score_columns_per_table(test_setting)
      report = new(:landscape)
    end

    report.build(entity_configuration, year, school_calendar_step, students, unity, classroom, test_setting)
  end

  # Maior quantidade de notas de uma disciplina na etapa: é a quantidade de colunas de nota da tabela.
  def self.score_columns_count(unity, classroom, school_calendar_step)
    discipline_ids = Discipline.by_classroom(classroom.id).select(:id)
    start_at = school_calendar_step.start_at
    end_at = school_calendar_step.end_at

    avaliations_count = Avaliation.by_unity_id(unity.id)
                                  .by_classroom_id(classroom.id)
                                  .by_discipline_id(discipline_ids)
                                  .by_test_date_between(start_at, end_at)
                                  .group('avaliations.discipline_id')
                                  .count
    complementary_exams_count = ComplementaryExam.by_unity_id(unity.id)
                                                 .by_classroom_id(classroom.id)
                                                 .by_discipline_id(discipline_ids)
                                                 .by_date_range(start_at, end_at)
                                                 .group(:discipline_id)
                                                 .count

    avaliations_count.merge(complementary_exams_count) { |_discipline_id, avaliations, exams| avaliations + exams }
                     .values.max.to_i
  end

  def build(entity_configuration, year, school_calendar_step, students, unity, classroom, test_setting)
    @entity_configuration = entity_configuration
    @year = year
    @school_calendar_step = school_calendar_step
    @students = students
    @unity = unity
    @classroom = classroom
    @test_setting = test_setting
    @show_subtitles = false
    @active_search = false
    @any_dependence = false
    @display_header_on_all_reports_pages = true

    header
    body
    footer

    self
  end

  # Quantas colunas de nota cabem na tabela do documento atual.
  def score_columns_per_table(test_setting)
    available_width = bounds.width - DISCIPLINE_COLUMN_WIDTH - ABSENCES_COLUMN_WIDTH

    [(available_width / score_column_width(test_setting)).floor, 1].max
  end

  private

  def header
    header_cell = make_cell(content: 'Registro de notas parciais', size: 12, font_style: :bold, background_color: 'DEDEDE', height: 20, padding: [2, 2, 4, 4], align: :center, colspan: 2)
    begin
      logo_cell = make_cell(image: @entity_configuration.cached_logo, fit: [50, 50], width: 70, rowspan: 4, position: :center, vposition: :center)
    rescue
      logo_cell = make_cell(content: '', width: 70, rowspan: 4)
    end

    entity_name = @entity_configuration ? @entity_configuration.entity_name : ''
    organ_name = @entity_configuration ? @entity_configuration.organ_name : ''

    entity_organ_and_unity_cell = make_cell(content: "#{entity_name}\n#{organ_name}\n#{@unity.name}", size: 12, leading: 1.5, align: :center, valign: :center, rowspan: 4, padding: [6, 0, 8, 0])

    header_table_data = [[header_cell],
                        [logo_cell, entity_organ_and_unity_cell]
                      ]

    page_header do
      table(header_table_data, width: bounds.width) do
        cells.border_width = 0.25
        row(0).border_top_width = 0.25
        row(-1).border_bottom_width = 0.25
        column(0).border_left_width = 0.25
        column(-1).border_right_width = 0.25
      end
    end
  end

  def identification(student)
    header_cell = make_cell(content: 'Identificação', size: 12, font_style: :bold, background_color: 'DEDEDE', height: 20, padding: [2, 2, 4, 4], align: :center, colspan: 2)

    unity_cell_header = make_cell(content: 'Unidade', size: 8, font_style: :bold, width: 100, borders: [:top, :left, :right], padding: [2, 2, 4, 4], colspan: 2)
    student_cell_header = make_cell(content: 'Aluno', size: 8, font_style: :bold, width: 100, borders: [:top, :left, :right], padding: [2, 2, 4, 4])
    classroom_cell_header = make_cell(content: 'Turma', size: 8, font_style: :bold, width: 100, borders: [:top, :left, :right], padding: [2, 2, 4, 4])
    year_cell_header = make_cell(content: 'Ano letivo', size: 8, font_style: :bold, borders: [:top, :left, :right], padding: [2, 2, 4, 4])
    step_cell_header = make_cell(content: 'Etapa', size: 8, font_style: :bold, borders: [:top, :left, :right], padding: [2, 2, 4, 4])

    unity_cell = make_cell(content: @unity.name, size: 10, width: 100, borders: [:left, :right], padding: [0, 2, 4, 4], colspan: 2)
    student_cell = make_cell(content: student.name, size: 10, borders: [:left, :right], padding: [0, 2, 4, 4])
    classroom_cell = make_cell(content: @classroom.description, size: 10, borders: [:left, :right], padding: [0, 2, 4, 4])
    year_cell = make_cell(content: @year.to_s, size: 10, borders: [:bottom, :left, :right], padding: [0, 2, 4, 4])
    step_cell = make_cell(content: @school_calendar_step.to_s, size: 10, borders: [:bottom, :left, :right], padding: [0, 2, 4, 4])

    identification_table_data = [
      [header_cell],
      [unity_cell_header],
      [unity_cell],
      [student_cell_header, classroom_cell_header],
      [student_cell, classroom_cell],
      [year_cell_header, step_cell_header],
      [year_cell, step_cell]
    ]

    table(identification_table_data, width: bounds.width) do
      cells.border_width = 0.25
      row(0).border_top_width = 0.25
      row(-1).border_bottom_width = 0.25
      column(0).border_left_width = 0.25
      column(-1).border_right_width = 0.25
    end

    move_down GAP
  end

  def disciplines_table(student)
    scores_by_discipline = scores_by_discipline(student)
    number_of_scores = [scores_by_discipline.values.map(&:size).max.to_i, 1].max
    rows = discipline_rows(student, scores_by_discipline, number_of_scores)
    score_blocks = score_blocks(number_of_scores)

    score_blocks.each_with_index do |score_indexes, index|
      last_block = index == score_blocks.size - 1
      title = disciplines_block_title(score_indexes, score_blocks.size)
      disciplines_block(title, rows, score_indexes, with_absences: last_block)
      move_down GAP unless last_block
    end

    move_down 50
    text('____________________________', size: 8, align: :center)
    text('Secretário(a) escolar', size: 10, align: :center)
  end

  # Divide as notas em blocos de tamanho igual, com diferença de no máximo uma coluna entre eles:
  # um último bloco com a sobra da divisão fica menor que os demais e, como a tabela ocupa a
  # largura da folha, estica as colunas de nota.
  def score_blocks(number_of_scores)
    blocks_count = (number_of_scores.to_f / score_columns_per_table(@test_setting)).ceil
    block_size, blocks_with_extra_score = number_of_scores.divmod(blocks_count)
    offset = 0

    Array.new(blocks_count) do |index|
      size = block_size + (index < blocks_with_extra_score ? 1 : 0)
      block = (offset...(offset + size)).to_a
      offset += size
      block
    end
  end

  def discipline_rows(student, scores_by_discipline, number_of_scores)
    scores_by_discipline.map do |discipline_id, scores|
      exempted_from_discipline = exempted_from_discipline?(student.id, discipline_id)
      @show_subtitles = true if exempted_from_discipline
      in_dependence = student_in_dependence?(student.id, discipline_id)
      row_scores = []

      number_of_scores.times do |index|
        score = exempted_from_discipline ? EXEMPTED : scores[index] || WITHOUT_NOTE

        # Aluno em dependência: exibe DEPENDENCE ("DP") nas avaliações sem nota lançada,
        # preservando a nota real onde houver.
        if in_dependence && score_without_note?(score)
          @show_subtitles = true
          @any_dependence = true
          score = DEPENDENCE
        end

        row_scores << score
      end

      {
        discipline: Discipline.find(discipline_id),
        scores: row_scores,
        absences: absences_count(student.id, discipline_id).to_s
      }
    end
  end

  def disciplines_block(title, rows, score_indexes, with_absences:)
    header_cell = make_cell(
      content: title, size: 12, font_style: :bold, height: 20, padding: [2, 2, 4, 4], align: :center
    )

    disciplines_table_block([[header_cell]], 'DEDEDE')
    # header: true repete a linha Disciplina/Nota/Faltas quando o bloco continua em outra página
    disciplines_table_block(disciplines_block_data(rows, score_indexes, with_absences), 'FFFFFF', repeat_header: true)
  end

  def disciplines_table_block(data, first_row_color, repeat_header: false)
    # com o cabeçalho repetido, o prawn-table conta a zebra a partir da primeira linha de dados
    body_row_colors = repeat_header ? ['DEDEDE', first_row_color] : [first_row_color, 'DEDEDE']

    table(data, row_colors: body_row_colors, width: bounds.width, header: repeat_header) do |t|
      t.cells.border_width = 0.25
      t.before_rendering_page do |page|
        page.row(0).border_top_width = 0.25
        page.row(-1).border_bottom_width = 0.25
        page.column(0).border_left_width = 0.25
        page.column(-1).border_right_width = 0.25
      end
    end
  end

  def disciplines_block_data(rows, score_indexes, with_absences)
    [disciplines_block_header(score_indexes.size, with_absences)] +
      rows.map { |row| disciplines_block_row(row, score_indexes, with_absences) }
  end

  def disciplines_block_header(score_count, with_absences)
    cells = [
      make_cell(
        content: 'Disciplina', align: :left, size: 8, font_style: :bold, width: DISCIPLINE_COLUMN_WIDTH,
        borders: [:top, :left, :right, :bottom], padding: [2, 2, 4, 4]
      )
    ]

    score_count.times do
      cells << make_cell(
        content: 'Nota', align: :center, size: 8, font_style: :bold, borders: [:top, :right, :bottom],
        padding: [2, 2, 4, 4]
      )
    end

    if with_absences
      cells << make_cell(
        content: 'Faltas', align: :center, size: 8, font_style: :bold, width: ABSENCES_COLUMN_WIDTH,
        borders: [:top, :right, :bottom], padding: [2, 2, 4, 4]
      )
    end

    cells
  end

  def disciplines_block_row(row, score_indexes, with_absences)
    cells = [
      make_cell(
        content: row[:discipline].to_s, align: :left, size: 10, width: DISCIPLINE_COLUMN_WIDTH,
        borders: [:left, :right, :bottom], padding: [4, 4, 4, 4]
      )
    ]

    row[:scores].values_at(*score_indexes).each do |score|
      cells << make_cell(content: score, align: :left, size: 10, borders: [:right, :bottom], padding: [4, 4, 4, 4])
    end

    if with_absences
      cells << make_cell(
        content: row[:absences], align: :center, size: 10, font_style: :bold, width: ABSENCES_COLUMN_WIDTH,
        borders: [:right, :bottom], padding: [2, 2, 4, 4]
      )
    end

    cells
  end

  def disciplines_block_title(score_indexes, blocks_count)
    return 'Informações gerais' if blocks_count == 1

    "Informações gerais - notas #{score_indexes.first + 1} a #{score_indexes.last + 1}"
  end

  def score_column_width(test_setting)
    widest_score = [formatted_maximum_score(test_setting), ACTIVE_SEARCH, DEPENDENCE].map do |text|
      width_of(text, size: 10)
    end.max
    header_width = width_of('Nota', size: 8, style: :bold)

    [widest_score.ceil + SCORE_CELL_HORIZONTAL_PADDING, header_width.ceil + SCORE_HEADER_HORIZONTAL_PADDING].max
  end

  def formatted_maximum_score(test_setting)
    number_with_precision(
      test_setting&.maximum_score || FALLBACK_MAXIMUM_SCORE,
      precision: test_setting&.number_of_decimal_places || 1
    )
  end

  def scores_by_discipline(student)
    disciplines = {}

    Discipline.by_classroom(@classroom.id).ordered.each do |discipline|
      discipline_scores = avaliation_scores(student, discipline)
      discipline_scores.concat(complementary_exam_scores(student, discipline))

      disciplines[discipline.id] = discipline_scores
    end

    disciplines
  end

  def avaliation_scores(student, discipline)
    avaliations = Avaliation.by_unity_id(@unity.id)
                            .by_classroom_id(@classroom.id)
                            .by_discipline_id(discipline.id)
                            .by_test_date_between(@school_calendar_step.start_at, @school_calendar_step.end_at)
                            .order(:test_date)

    avaliations.map { |avaliation| avaliation_score(student, avaliation) }.compact
  end

  def avaliation_score(student, avaliation)
    if exempted_avaliation?(student.id, avaliation.id)
      @show_subtitles = true
      return EXEMPTED
    end

    if in_active_search?(student.id, avaliation.test_date)
      @show_subtitles = true
      @active_search = true
      return ACTIVE_SEARCH
    end

    daily_note = get_daily_note(avaliation, student.id)
    recovery_diary_record = get_recovery_diary_record(avaliation)
    recovery_diary_record_note = recovery_diary_record&.students
                                                  &.by_student_id(student.id)
                                                  &.first
                                                  &.score

    score = [daily_note, recovery_diary_record_note].compact.max ||
            empty_note_mark(student, avaliation, recovery_diary_record)

    @show_subtitles = true if score == NOT_ENROLLED

    localize_score(score)
  end

  def complementary_exam_scores(student, discipline)
    fetch_complementary_exams(discipline.id).map do |complementary_exam|
      complementary_exam_score(student, complementary_exam)
    end
  end

  def complementary_exam_score(student, complementary_exam)
    if in_active_search?(student.id, complementary_exam.recorded_at)
      @show_subtitles = true
      @active_search = true
      return ACTIVE_SEARCH
    end

    score = complementary_exam.students.by_student_id(student.id).first.try(:score)
    score ||= enrolled_in_date?(complementary_exam.recorded_at, student.id) ? WITHOUT_NOTE : NOT_ENROLLED
    @show_subtitles = true if score == NOT_ENROLLED

    localize_score(score)
  end

  def body
    page_content do
      @students.each_with_index do |student, index|
        identification(student)
        disciplines_table(student)

        start_new_page if index != @students.size - 1
      end
    end
  end

  def footer
    page_footer(draw_datetime: true) do
      repeat(:all) do
        draw_text(subtitles_legend, size: 8, at: [0, 15]) if @show_subtitles
      end
    end
  end

  def subtitles_legend
    legend = "Legendas: #{NOT_ENROLLED} - Não enturmado, #{EXEMPTED} - Dispensado da avaliação ou disciplina"
    legend += ", #{ACTIVE_SEARCH} - Aluno em Busca Ativa" if @active_search
    legend += ", #{DEPENDENCE} - Aluno cursando dependência" if @any_dependence
    legend
  end

  # Considera "sem nota" a célula vazia, marcada como não enturmado (NOT_ENROLLED)
  # ou sem nota lançada (WITHOUT_NOTE, '-') — nesses casos exibe DEPENDENCE ("DP")
  # para o aluno em dependência.
  def score_without_note?(score)
    score.blank? || score == NOT_ENROLLED || score == WITHOUT_NOTE
  end

  def student_in_dependence?(student_id, discipline_id)
    dependence_discipline_ids(student_id).include?(discipline_id)
  end

  def dependence_discipline_ids(student_id)
    @dependence_discipline_ids ||= {}
    @dependence_discipline_ids[student_id] ||= begin
      enrollment = student_enrollment(student_id)

      if enrollment
        StudentEnrollmentDependence.by_student_enrollment(enrollment).pluck(:discipline_id)
      else
        []
      end
    end
  end

  def localize_score(value)
    return value unless value.is_a? Numeric
    number_with_precision(value, precision: @test_setting.number_of_decimal_places||1)
  end

  def absences_count(student_id, discipline_id)
    if @classroom.first_exam_rule.frequency_type == "2"
      DailyFrequencyStudent.general_by_classroom_discipline_student_date_between(
        @classroom.id, discipline_id, student_id, @school_calendar_step.start_at, @school_calendar_step.end_at
      ).absences.count
    else
      @global_absences_count ||= DailyFrequencyStudent.general_by_classroom_student_date_between(
        @classroom.id, student_id, @school_calendar_step.start_at, @school_calendar_step.end_at
      ).absences.count
    end
  end

  def exempted_avaliation?(student_id, avaliation_id)
    AvaliationExemption.by_student(student_id)
                       .by_avaliation(avaliation_id)
                       .any?
  end

  def student_enrollment(student_id)
    # Filtra pela turma do relatório para evitar pegar matrícula errada quando o aluno
    # tem mais de uma matrícula no ano (ex.: regular + dependência em turmas distintas).
    @student_enrollments ||= {}
    @student_enrollments[student_id] ||= StudentEnrollment.by_student(student_id)
                                                          .by_classroom(@classroom.id)
                                                          .by_date_range(@school_calendar_step.start_at, @school_calendar_step.end_at)
                                                          .by_year(@classroom.year)
                                                          .first
  end

  def in_active_search?(student_id, date)
    enrollment = student_enrollment(student_id)
    return false unless enrollment

    ActiveSearch.new.in_active_search?(enrollment.id, date)
  end

  def exempted_from_discipline?(student_id, discipline_id)
    return false unless student_enrollment(student_id)
    step_number = @school_calendar_step.to_number

    student_enrollment(student_id).exempted_disciplines.by_discipline(discipline_id)
                                                       .by_step_number(step_number)
                                                       .any?
  end

  def fetch_complementary_exams(discipline_id)
    complementary_exams = ComplementaryExam.by_unity_id(@unity.id)
                              .by_classroom_id(@classroom.id)
                              .by_discipline_id(discipline_id)
                              .by_date_range(@school_calendar_step.start_at, @school_calendar_step.end_at)
                              .ordered
  end

  def enrolled_in_date?(test_date, student_id)
    StudentEnrollmentClassroom.by_classroom(@classroom.id)
                              .by_student(student_id)
                              .where('? <= left_at', test_date)
                              .exists?
  end

  def get_daily_note(avaliation, student_id)
    DailyNoteStudent.by_avaliation(avaliation.id)
                    .by_student_id(student_id)
                    .first
                    .try(:note)
  end

  def get_recovery_diary_record(avaliation)
    AvaliationRecoveryDiaryRecord.by_avaliation_id(avaliation.id)
                                 &.first
                                 &.recovery_diary_record
  end

  def empty_note_mark(student, avaliation, recovery_diary_record)
    if enrolled_in_date?(avaliation.test_date, student.id) ||
       enrolled_in_date?(recovery_diary_record&.test_date, student.id)
      WITHOUT_NOTE
    else
      NOT_ENROLLED
    end
  end
end
