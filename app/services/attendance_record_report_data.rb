# Monta todos os dados do relatório de registro de frequência já paginados e prontos para a
# view HTML, substituindo a montagem que era feita direto em células do Prawn.
#
# Toda a leitura de dados acontece em uma única passada apoiada em índices pré-calculados
# (frequências por aluno, dependências, dispensas, busca ativa, etapas e eventos), o que
# elimina os `detect` dentro do laço de células e as consultas repetidas que existiam quando
# o cálculo de faltas era refeito para montar o percentual de frequência.
class AttendanceRecordReportData
  include StudentSituationMarkers

  # Número de alunos impressos por página
  STUDENTS_BY_PAGE_COUNT = 29

  # Fator que representa a quantidade de alunos com nome social necessária para reduzir 1 aluno por página
  SOCIAL_NAME_REDUCTION_FACTOR = 2

  # Número de colunas (frequências + eventos) impressas por página
  COLUMNS_BY_PAGE_COUNT = 40

  # Prioridade da coluna dentro do mesmo dia: o menor valor é impresso primeiro
  FREQUENCY_COLUMN_PRIORITY = 0
  EVENT_COLUMN_PRIORITY = 1

  BASE_LEGEND = "Legenda: #{NOT_ENROLLED} - Não enturmado, #{EXEMPTED} - Dispensado da disciplina, " \
                'FJ - Falta justificada'.freeze

  def self.call(params)
    new(params).call
  end

  def initialize(params)
    @entity_configuration = params.fetch(:entity_configuration)
    @teacher = params.fetch(:teacher)
    @year = params.fetch(:year)
    @start_at = params.fetch(:start_at)
    @end_at = params.fetch(:end_at)
    @daily_frequencies = params.fetch(:daily_frequencies)
    @enrollment_classrooms = params.fetch(:enrollment_classrooms_list)
    @events = params.fetch(:events)
    @school_calendar = params.fetch(:school_calendar)
    @second_teacher_signature = ActiveRecord::Type::Boolean.new.cast(params.fetch(:second_teacher_signature))
    @current_user = params.fetch(:current_user)
    @classroom_id = params.fetch(:classroom_id)

    general_configuration = GeneralConfiguration.current
    @show_percentage_on_attendance = general_configuration.show_percentage_on_attendance_record_report
    @show_inactive_enrollments = general_configuration.show_inactive_enrollments
    @do_not_send_justified_absence = general_configuration.do_not_send_justified_absence
    @allow_active_search_frequency = general_configuration.allow_active_search_frequency
    @display_header_on_all_pages = general_configuration.display_header_on_all_reports_pages
    @hide_no_school_events = general_configuration.hide_no_school_events_on_attendance_record_report

    # Sinalizam que o marcador já apareceu no relatório: uma vez incluído na legenda, ele não
    # volta a ser incluído nos blocos seguintes.
    @exists_legend_active_search = false
    @exists_legend_hybrid = false
    @exists_legend_remote = false
    @any_student_with_dependence = false
  end

  def call
    # Frequências sem nenhum aluno lançado não entram no relatório nem em "Aulas dadas".
    @printable_daily_frequencies = @daily_frequencies.reject { |daily_frequency| daily_frequency.students.empty? }

    # A lista completa de enturmações continua sendo a base do percentual de frequência; o
    # grid, quando não exibe enturmações inativas, imprime apenas uma linha por aluno.
    @printable_enrollment_classrooms =
      if @show_inactive_enrollments
        @enrollment_classrooms
      else
        @enrollment_classrooms.uniq { |enrollment_classroom| enrollment_classroom[:student].id }
      end

    build_indexes

    pages = build_pages

    {
      header: header,
      show_percentage: @show_percentage_on_attendance,
      second_teacher_signature: @second_teacher_signature,
      any_student_with_dependence: @any_student_with_dependence,
      columns_count: @show_percentage_on_attendance ? 45 : 44,
      classes_given: @printable_daily_frequencies.count,
      pages: pages
    }
  end

  private

  def header
    first_daily_frequency = @daily_frequencies.first

    {
      logo_data_uri: logo_data_uri,
      entity_name: @entity_configuration.try(:entity_name).to_s,
      organ_name: @entity_configuration.try(:organ_name).to_s,
      unity_name: first_daily_frequency.unity.name,
      classroom_description: first_daily_frequency.classroom.description,
      year: @year.to_s,
      period: "De #{@start_at} a #{@end_at}",
      discipline: discipline_display,
      teacher_name: report_teacher.try(:name).to_s
    }
  end

  def logo_data_uri
    @entity_configuration.try(:logo_base64_data_uri)
  rescue StandardError => e
    Rails.logger.warn("[AttendanceRecordReportData] falha ao carregar o brasão: #{e.message}")

    nil
  end

  def discipline_display
    return 'Geral' if discipline.blank?

    discipline.to_s
  end

  def discipline
    @discipline ||= @daily_frequencies.first.discipline
  end

  # Para usuários administrativos o professor selecionado só é exibido se ele leciona na turma;
  # caso contrário exibe o primeiro professor vinculado a ela.
  def report_teacher
    return @report_teacher if defined?(@report_teacher)

    @report_teacher =
      if @current_user.current_role_is_admin_or_employee?
        classroom_teachers = Teacher.joins(:teacher_discipline_classrooms)
                                    .where(teacher_discipline_classrooms: { classroom_id: @classroom_id })
                                    .distinct

        classroom_teachers.include?(@teacher) ? @teacher : classroom_teachers.first
      else
        @teacher
      end
  end

  def build_indexes
    build_daily_frequency_students_index
    build_dependences_index
    build_exempts_index
    build_active_searches_index
    build_no_school_days_index
    build_frequency_percentages
  end

  # Ids das matrículas exibidas no grid.
  def printable_student_enrollment_ids
    @printable_student_enrollment_ids ||= @printable_enrollment_classrooms.map { |enrollment_classroom|
      enrollment_classroom[:student_enrollment].id
    }.uniq
  end

  # Ids de todas as matrículas retornadas para o período, base do percentual de frequência.
  def student_enrollment_ids
    @student_enrollment_ids ||= @enrollment_classrooms.map { |enrollment_classroom|
      enrollment_classroom[:student_enrollment].id
    }
  end

  # Indexa as linhas de frequência por [frequência, aluno]. A associação já vem pré-carregada
  # pela DailyFrequencyQuery, então não há consulta adicional aqui.
  def build_daily_frequency_students_index
    @students_by_frequency = {}
    @active_student_by_frequency = {}

    @daily_frequencies.each do |daily_frequency|
      daily_frequency.students.each do |daily_frequency_student|
        key = [daily_frequency.id, daily_frequency_student.student_id]

        (@students_by_frequency[key] ||= []) << daily_frequency_student
        @active_student_by_frequency[key] ||= daily_frequency_student if daily_frequency_student.active
      end
    end
  end

  def build_dependences_index
    @dependences = {}

    StudentEnrollmentDependence.where(student_enrollment_id: printable_student_enrollment_ids).each do |dependence|
      @dependences[[dependence.student_enrollment_id, dependence.discipline_id]] = true
    end
  end

  def build_exempts_index
    @exempts = {}

    StudentEnrollmentExemptedDiscipline.by_student_enrollment(printable_student_enrollment_ids).each do |exempted|
      exempted.steps.split(',').each do |step|
        @exempts[[exempted.student_enrollment_id, exempted.discipline_id, step]] = true
      end
    end
  end

  def build_active_searches_index
    @active_searches = {}

    dates = @daily_frequencies.map(&:frequency_date).uniq

    ActiveSearch.new.in_active_search_in_range(printable_student_enrollment_ids, dates).each do |active_search|
      (@active_searches[active_search[:date]] ||= Set.new).merge(active_search[:student_ids])
    end
  end

  def build_no_school_days_index
    @no_school_days = Set.new

    @events.each do |event|
      @no_school_days << event[:date] if event[:type].eql?(EventTypes::NO_SCHOOL)
    end
  end

  def student_id_by_enrollment
    @student_id_by_enrollment ||= @printable_enrollment_classrooms.each_with_object({}) do |enrollment_classroom, hash|
      hash[enrollment_classroom[:student_enrollment].id] = enrollment_classroom[:student].id
    end
  end

  def step_number(daily_frequency)
    classroom_id = daily_frequency.classroom_id
    date = daily_frequency.frequency_date.to_date

    @steps_by_classroom ||= {}
    @steps_by_classroom[classroom_id] ||= StepsFetcher.new(daily_frequency.classroom).steps

    @steps_by_date ||= {}
    @steps_by_date[classroom_id] ||= {}

    return @steps_by_date[classroom_id][date] if @steps_by_date[classroom_id].key?(date)

    step = @steps_by_classroom[classroom_id].find { |current_step|
      current_step[:start_at] <= daily_frequency.frequency_date &&
        current_step[:end_at] >= daily_frequency.frequency_date
    }

    @steps_by_date[classroom_id][date] = step&.to_number
  end

  def exempted_from_discipline?(student_enrollment, daily_frequency)
    return false if daily_frequency.discipline_id.blank?

    step = step_number(daily_frequency)
    return false unless step

    @exempts[[student_enrollment.id, daily_frequency.discipline_id, step.to_s]] == true
  end

  def in_active_search?(student_enrollment, daily_frequency)
    students_in_active_search = @active_searches[daily_frequency.frequency_date]

    return false if students_in_active_search.blank?

    students_in_active_search.include?(student_id_by_enrollment[student_enrollment.id])
  end

  def student_has_dependence?(student_enrollment, daily_frequency)
    @dependences[[student_enrollment.id, daily_frequency.discipline_id]] == true
  end

  # Datas de entrada e saída de cada enturmação convertidas uma única vez: o relatório consulta
  # a vigência do aluno em cada célula e a conversão repetida das strings era significativa.
  # Enturmação sem data de saída é considerada vigente até o fim do ano corrente.
  def enrollment_dates(student_enrollment_classroom)
    @enrollment_dates ||= {}

    @enrollment_dates[student_enrollment_classroom.id] ||= begin
      left_at = student_enrollment_classroom.left_at

      {
        joined_at: student_enrollment_classroom.joined_at.to_date,
        left_at: left_at.empty? ? Date.current.end_of_year : left_at.to_date
      }
    end
  end

  # ---------------------------------------------------------------------------------------
  # Percentual de frequência (coluna "Freq.")
  # ---------------------------------------------------------------------------------------

  # Reproduz o cálculo que era feito no form: os dias considerados são os das frequências do
  # período em que o aluno estava enturmado e a divisão do percentual é inteira.
  def build_frequency_percentages
    @frequency_percentages = {}

    return unless @show_percentage_on_attendance
    return if @daily_frequencies.empty? || student_enrollment_ids.empty?

    enrollment_by_student_and_date = build_enrollment_by_student_and_date
    inactive_dates = build_inactive_dates

    absences_by_enrollment = {}
    counted_days_by_student = {}

    @daily_frequencies.each do |daily_frequency|
      frequency_date = daily_frequency.frequency_date

      daily_frequency.students.each do |daily_frequency_student|
        student_id = daily_frequency_student.student_id
        next if student_id.blank?

        student_enrollment_id = enrollment_by_student_and_date[student_id].try(:[], frequency_date)
        next if student_enrollment_id.nil?

        counted_days_by_student[student_id] ||= 0
        count_day = !inactive_dates[student_enrollment_id].try(:include?, frequency_date)
        counted_days_by_student[student_id] += 1 if count_day

        if !daily_frequency_student.present && count_day
          absences_by_enrollment[student_enrollment_id] ||= { absences: 0, count_days: 0 }

          unless @do_not_send_justified_absence && daily_frequency_student.absence_justification_student_id.present?
            absences_by_enrollment[student_enrollment_id][:absences] += 1
          end
        end

        if absences_by_enrollment[student_enrollment_id]
          absences_by_enrollment[student_enrollment_id][:count_days] = counted_days_by_student[student_id]
        end
      end
    end

    absences_by_enrollment.each do |student_enrollment_id, data|
      count_days = data[:count_days].to_i

      @frequency_percentages[student_enrollment_id] =
        if count_days.positive?
          "#{100 - ((data[:absences].to_i * 100) / count_days)}%"
        else
          '100%'
        end
    end
  end

  # Mapeia, por aluno e data, a matrícula vigente. Considera todas as enturmações do aluno na
  # turma (não apenas as listadas no relatório) e, havendo mais de uma vigente na data, vale a
  # última pela ordem de entrada.
  def build_enrollment_by_student_and_date
    student_ids = @daily_frequencies.flat_map(&:students).map(&:student_id).uniq
    dates = @daily_frequencies.map(&:frequency_date).uniq
    enrollment_by_student_and_date = {}

    StudentEnrollmentClassroom.by_classroom(@classroom_id)
                              .by_student(student_ids)
                              .includes(student_enrollment: :student)
                              .active
                              .ordered
                              .each do |enrollment_classroom|
      joined_at = enrollment_classroom.joined_at.to_date
      left_at = enrollment_classroom.left_at.to_date
      student_enrollment = enrollment_classroom.student_enrollment

      next if joined_at.nil? || student_enrollment.nil?

      dates.each do |date|
        next if date < joined_at
        next if left_at.present? && date >= left_at

        (enrollment_by_student_and_date[student_enrollment.student_id] ||= {})[date] = student_enrollment.id
      end
    end

    enrollment_by_student_and_date
  end

  # Datas em que a matrícula não está coberta por nenhuma das enturmações listadas.
  def build_inactive_dates
    dates = @daily_frequencies.map(&:frequency_date).uniq
    covered_dates = Hash.new { |hash, key| hash[key] = Set.new }

    @enrollment_classrooms.each do |enrollment_classroom|
      student_enrollment_id = enrollment_classroom[:student_enrollment].id
      enrollment_period = enrollment_dates(enrollment_classroom[:student_enrollment_classroom])

      dates.each do |date|
        if date >= enrollment_period[:joined_at] && date < enrollment_period[:left_at]
          covered_dates[student_enrollment_id] << date
        end
      end
    end

    inactive_dates = {}

    student_enrollment_ids.uniq.each do |student_enrollment_id|
      covered = covered_dates[student_enrollment_id]
      uncovered = dates.reject { |date| covered.include?(date) }

      inactive_dates[student_enrollment_id] = Set.new(uncovered) if uncovered.any?
    end

    inactive_dates
  end

  # ---------------------------------------------------------------------------------------
  # Montagem das páginas
  # ---------------------------------------------------------------------------------------

  def build_pages
    columns_slices = sorted_columns.each_slice(COLUMNS_BY_PAGE_COUNT).to_a
    pages = []

    columns_slices.each_with_index do |columns_slice, slice_index|
      block = build_block(columns_slice)
      last_block = slice_index == columns_slices.size - 1

      # Bloco sem nenhum aluno ocupa uma página sem a grade, só com a legenda
      rows_slices = block[:rows].empty? ? [[]] : block[:rows].each_slice(students_by_page(block[:rows])).to_a

      rows_slices.each_with_index do |rows_slice, page_index|
        last_page_of_block = page_index == rows_slices.size - 1
        last_page = last_block && last_page_of_block

        pages << {
          show_grid: rows_slice.any?,
          class_numbers: block[:class_numbers],
          days: block[:days],
          months: block[:months],
          rows: rows_slice,
          legend: block[:legend],
          show_classes_given: last_page && rows_slice.any?,
          extra_school_events_text: (extra_school_events_text if last_page)
        }
      end
    end

    # Sem nenhuma coluna a imprimir, o relatório sai com uma página só com o cabeçalho e as assinaturas
    pages << empty_page if pages.empty?

    pages.each_with_index do |page, index|
      page[:show_report_header] = @display_header_on_all_pages || index.zero?
      page[:number] = "Página #{index + 1} de #{pages.size}"
    end

    pages
  end

  def empty_page
    {
      show_grid: false,
      class_numbers: [],
      days: [],
      months: [],
      rows: [],
      legend: nil,
      show_classes_given: false,
      extra_school_events_text: nil
    }
  end

  # Colunas ordenadas por dia. Dentro do dia vêm as aulas, por turno, número da aula e id, e depois o evento,
  # que não tem número de aula. O turno vem antes porque, em turma de período integral, o mesmo número de aula
  # existe em mais de um turno; o `to_i` cobre a frequência geral, que não tem turno nem número de aula.
  # O fatiamento por página acontece sobre esta lista: frequências fora de etapa ou em dia não letivo ocupam
  # posição no bloco, mas não geram coluna.
  def sorted_columns
    frequency_columns = @printable_daily_frequencies.map { |daily_frequency|
      {
        type: :frequency,
        date: daily_frequency.frequency_date,
        record: daily_frequency,
        sort_key: [
          daily_frequency.frequency_date,
          FREQUENCY_COLUMN_PRIORITY,
          daily_frequency.period.to_i,
          daily_frequency.class_number.to_i,
          daily_frequency.id
        ]
      }
    }

    event_columns = displayable_events.map { |event|
      { type: :event, date: event[:date], record: event, sort_key: [event[:date], EVENT_COLUMN_PRIORITY, 0, 0, 0] }
    }

    (frequency_columns + event_columns).sort_by { |column| column[:sort_key] }
  end

  # Com a ocultação ligada, o evento não letivo sai só das colunas: @no_school_days continua com todos os
  # eventos, porque é ele que descarta a frequência lançada em dia não letivo — sem isso ela seria impressa
  # no lugar do evento oculto.
  def displayable_events
    return @events unless @hide_no_school_events

    @events.reject { |event| event[:type].eql?(EventTypes::NO_SCHOOL) }
  end

  def build_block(columns_slice)
    class_numbers = []
    days = []
    months = []
    students = {}

    @legend = BASE_LEGEND.dup

    columns_slice.each do |column|
      if column[:type] == :frequency
        daily_frequency = column[:record]
        next unless printable_frequency?(daily_frequency)

        build_frequency_column(daily_frequency, class_numbers, days, months, students)
      else
        build_event_column(column[:record], class_numbers, days, months, students)
      end
    end

    {
      class_numbers: class_numbers,
      days: days,
      months: months,
      legend: @legend,
      rows: build_rows(students)
    }
  end

  def printable_frequency?(daily_frequency)
    step_number(daily_frequency).present? && !@no_school_days.include?(daily_frequency.frequency_date)
  end

  def build_frequency_column(daily_frequency, class_numbers, days, months, students)
    class_numbers << daily_frequency.class_number.to_s
    days << daily_frequency.frequency_date.day.to_s
    months << daily_frequency.frequency_date.month.to_s

    @printable_enrollment_classrooms.each do |enrollment_classroom|
      student_enrollment = enrollment_classroom[:student_enrollment]
      student = enrollment_classroom[:student]
      student_enrollment_classroom = enrollment_classroom[:student_enrollment_classroom]

      student_frequency = student_frequency_for(daily_frequency, enrollment_classroom)

      student_row = (students[student_enrollment_classroom.id] ||= new_student_row)
      student_row[:name] = student.to_s
      student_row[:social_name] = student.social_name
      student_row[:dependence] ||= student_has_dependence?(student_enrollment, daily_frequency)
      student_row[:sequence] ||= student_enrollment_classroom.sequence if @show_inactive_enrollments
      @any_student_with_dependence ||= student_row[:dependence]

      if @show_percentage_on_attendance
        student_row[:frequency_percentage] = @frequency_percentages[student_enrollment.id]
      end

      student_row[:absences] += absences_for(student_frequency)

      hybrid_or_remote = hybrid_or_remote_marker(daily_frequency, student_enrollment)

      student_row[:cells] << (hybrid_or_remote || frequency_marker(student_frequency))
    end
  end

  def build_event_column(event, class_numbers, days, months, students)
    event_legend = ", #{event[:legend]} - #{event[:description]}"
    @legend += event_legend unless @legend.include?(event_legend)

    class_numbers << ''
    days << event[:date].day.to_s
    months << event[:date].month.to_s

    @printable_enrollment_classrooms.each do |enrollment_classroom|
      student_enrollment = enrollment_classroom[:student_enrollment]
      student = enrollment_classroom[:student]
      student_enrollment_classroom = enrollment_classroom[:student_enrollment_classroom]

      student_row = (students[student_enrollment_classroom.id] ||= new_student_row)
      student_row[:name] = student.to_s
      student_row[:social_name] = student.social_name
      student_row[:sequence] ||= student_enrollment_classroom.sequence if @show_inactive_enrollments

      if @show_percentage_on_attendance
        student_row[:frequency_percentage] = @frequency_percentages[student_enrollment.id]
      end

      student_row[:cells] << event[:legend].to_s
    end
  end

  def new_student_row
    {
      name: nil,
      social_name: nil,
      dependence: false,
      sequence: nil,
      absences: 0,
      cells: [],
      frequency_percentage: nil
    }
  end

  def student_frequency_for(daily_frequency, enrollment_classroom)
    student_enrollment = enrollment_classroom[:student_enrollment]
    student = enrollment_classroom[:student]
    student_enrollment_classroom = enrollment_classroom[:student_enrollment_classroom]

    return ExemptedDailyFrequencyStudent.new if exempted_from_discipline?(student_enrollment, daily_frequency)

    if in_active_search?(student_enrollment, daily_frequency)
      if @allow_active_search_frequency
        return active_student_frequency(daily_frequency, student) || NullDailyFrequencyStudent.new
      end

      unless @exists_legend_active_search
        @exists_legend_active_search = true
        @legend += ", #{ACTIVE_SEARCH} - Aluno em Busca Ativa"
      end

      return ActiveSearchFrequencyStudent.new
    end

    if @show_inactive_enrollments
      frequency_date = daily_frequency.frequency_date.to_date
      dates = enrollment_dates(student_enrollment_classroom)

      # Fora do período de enturmação o aluno é marcado como não enturmado; dentro dele, a
      # ausência de lançamento deixa a célula vazia.
      unless frequency_date >= dates[:joined_at] && frequency_date < dates[:left_at]
        return NullDailyFrequencyStudent.new
      end

      return active_student_frequency(daily_frequency, student)
    end

    active_student_frequency(daily_frequency, student) || NullDailyFrequencyStudent.new
  end

  def active_student_frequency(daily_frequency, student)
    @active_student_by_frequency[[daily_frequency.id, student.id]]
  end

  # Reproduz o DailyFrequencyStudent#to_s, mas resolvendo o caractere de presença uma única vez
  # por relatório: o dicionário de termos é lido do cache em disco e consultá-lo a cada célula
  # respondia por boa parte do tempo de geração.
  def frequency_marker(student_frequency)
    return student_frequency.to_s unless student_frequency.is_a?(DailyFrequencyStudent)
    return 'FJ' if student_frequency.absence_justification_student_id
    return presence_character if student_frequency.present?

    'F'
  end

  def presence_character
    return @presence_character if defined?(@presence_character)

    @presence_character = TermsDictionary.cached_current.try(:presence_identifier_character) || '.'
  end

  # Só conta falta quando existe lançamento marcando ausência; célula vazia e marcadores
  # (dispensado, não enturmado, busca ativa) não somam. `present?` aqui é o método gerado pelo
  # ActiveRecord para a coluna `present` do lançamento, não o `present?` do ActiveSupport.
  def absences_for(student_frequency)
    return 0 if student_frequency.nil?
    return 0 if student_frequency.present?
    return 0 if @do_not_send_justified_absence && student_frequency.try(:absence_justification_student_id)

    1
  end

  def hybrid_or_remote_marker(daily_frequency, student_enrollment)
    student_frequency = @students_by_frequency[[daily_frequency.id, student_enrollment.student_id]].try(:first)

    return if student_frequency.blank?
    return if student_frequency.type_of_teaching == TypesOfTeaching::PRESENTIAL

    if student_frequency.type_of_teaching == TypesOfTeaching::HYBRID
      unless @exists_legend_hybrid
        @exists_legend_hybrid = true
        @legend += ', S - Modalidade semipresencial'
      end

      'S'
    else
      unless @exists_legend_remote
        @exists_legend_remote = true
        @legend += ', R - Modalidade remota'
      end

      'R'
    end
  end

  # Alunos cursando dependência são impressos ao final da lista, com numeração própria.
  def build_rows(students)
    regular_rows, dependence_rows = students.values.partition { |student_row| !student_row[:dependence] }

    sequence = 0
    regular_rows.each do |student_row|
      sequence += 1
      student_row[:sequence_label] = @show_inactive_enrollments ? student_row[:sequence].to_s : sequence.to_s
    end

    dependence_sequence = 0
    dependence_rows.each do |student_row|
      dependence_sequence += 1
      student_row[:sequence_label] = dependence_sequence.to_s
    end

    regular_rows + dependence_rows
  end

  def students_by_page(rows)
    students_with_social_name = rows.count { |student_row| student_row[:social_name].present? }

    second_signature_offset = @second_teacher_signature ? 3 : 0
    social_name_factor = students_with_social_name / SOCIAL_NAME_REDUCTION_FACTOR
    events_description_offset = extra_school_events.any? ? 3 : 0

    [STUDENTS_BY_PAGE_COUNT - second_signature_offset - social_name_factor - events_description_offset, 1].max
  end

  def extra_school_events
    @extra_school_events ||= @school_calendar.events.select { |event|
      event.event_type == EventTypes::EXTRA_SCHOOL &&
        event.show_in_frequency_record &&
        include_event_date?(event)
    }
  end

  def include_event_date?(event)
    ((event.start_date..event.end_date).to_a & (@start_at.to_date..@end_at.to_date).to_a).any?
  end

  def extra_school_events_text
    return if extra_school_events.empty?

    extra_school_events.map { |event|
      "#{event.description}: #{event_dates(event)}"
    }.join(', ')
  end

  def event_dates(event)
    return event.start_date.strftime('%d/%m/%Y').to_s if event.start_date == event.end_date

    "#{event.start_date.strftime('%d/%m/%Y')} à #{event.end_date.strftime('%d/%m/%Y')}"
  end
end
