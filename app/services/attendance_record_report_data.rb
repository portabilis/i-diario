# Monta os dados do registro de frequência já paginados e prontos para a view HTML.
#
# A leitura de dados acontece em uma única passada apoiada em índices pré-calculados (frequências por
# aluno, dependências, dispensas, busca ativa, etapas e eventos): nenhuma célula faz consulta nem busca
# linear.
class AttendanceRecordReportData
  include StudentSituationMarkers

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
    @show_total_absences = general_configuration.show_total_absences_on_attendance_record_report

    # Sinalizam que o marcador já apareceu no relatório: uma vez incluído na legenda, ele não
    # volta a ser incluído nos blocos seguintes.
    @exists_legend_active_search = false
    @exists_legend_hybrid = false
    @exists_legend_remote = false
    @any_student_with_dependence = false

    # Faltas de cada enturmação acumuladas de todos os blocos já montados. É ele que alimenta a coluna
    # de total de faltas das páginas do último bloco com alunos.
    @total_absences = Hash.new(0)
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
      columns_count: columns_count,
      classes_given: @printable_daily_frequencies.count,
      pages: pages
    }
  end

  private

  # Colunas da grade na última página, onde sai a linha de "Aulas dadas": Nº, nome, rótulos, as aulas
  # e as faltas, mais o percentual e o total de faltas quando ligados.
  def columns_count
    COLUMNS_BY_PAGE_COUNT + 4 + (@show_percentage_on_attendance ? 1 : 0) + (@show_total_absences ? 1 : 0)
  end

  def header
    return @header if @header

    first_daily_frequency = @daily_frequencies.first

    @header = {
      logo_data_uri: @entity_configuration.try(:logo_base64_data_uri),
      entity_name: @entity_configuration.try(:entity_name).to_s,
      organ_name: @entity_configuration.try(:organ_name).to_s,
      unity_name: first_daily_frequency.unity.name,
      classroom_description: first_daily_frequency.classroom.description,
      year: @year.to_s,
      period: "De #{@start_at} a #{@end_at}",
      discipline: discipline_display,
      teacher_name: report_teacher.try(:name).to_s
    }
    @header[:column_widths] = header_layout.column_widths
    @header
  end

  # Uma instância só para a view e para o paginador: as larguras que a view desenha são as mesmas em que o
  # paginador mede a quebra dos textos do cabeçalho.
  def header_layout
    @header_layout ||= AttendanceRecordReportHeaderLayout.new(
      entity_texts: header.values_at(:entity_name, :organ_name, :unity_name),
      classroom: header[:classroom_description], year: header[:year], period: header[:period],
      discipline: header[:discipline], teacher: header[:teacher_name]
    )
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

  # Datas de entrada e saída de cada enturmação, convertidas uma vez por enturmação porque a vigência do
  # aluno é consultada em cada célula. Enturmação sem data de saída é vigente até o fim do ano corrente.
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

  # Percentual de frequência por matrícula (coluna "Freq."), calculado sobre todas as enturmações do
  # período, inclusive as que o grid agrupa em uma linha por aluno.
  def build_frequency_percentages
    @frequency_percentages =
      if @show_percentage_on_attendance
        AttendanceRecordFrequencyPercentage.call(
          daily_frequencies: @daily_frequencies,
          enrollment_classrooms: @enrollment_classrooms,
          classroom_id: @classroom_id,
          do_not_send_justified_absence: @do_not_send_justified_absence
        )
      else
        {}
      end
  end

  # ---------------------------------------------------------------------------------------
  # Montagem das páginas
  # ---------------------------------------------------------------------------------------

  def build_pages
    band_text, own_page_text = extra_school_events.band_and_page_texts
    # Todos os blocos são montados antes da paginação: o aviso de dependência, que aumenta a faixa
    # do rodapé de todas as páginas, só é conhecido depois de percorrer todas as colunas.
    blocks = sorted_columns.each_slice(COLUMNS_BY_PAGE_COUNT).map { |columns_slice| build_block(columns_slice) }
    paginator = build_paginator(extra_school_events_band: band_text.present?)

    pages = paginator.paginate(blocks).map do |paginated|
      block = paginated[:block]
      rows = paginated[:rows]

      {
        show_grid: rows.any?,
        show_total_absences: paginated[:total_absences_column],
        class_numbers: block[:class_numbers],
        days: block[:days],
        months: block[:months],
        rows: rows,
        legend: block[:legend],
        show_classes_given: paginated[:last_page] && rows.any?,
        extra_school_events_text: (band_text if paginated[:last_page]),
        events_page_text: nil,
        footer_height: paginated[:footer_height]
      }
    end

    # Sem nenhuma coluna a imprimir, o relatório sai com uma página só com o cabeçalho e as assinaturas, sem
    # observações; havendo colunas, o texto de observações que não cabe na faixa ganha uma página própria.
    if pages.empty?
      pages << empty_page(paginator)
    elsif own_page_text
      pages << empty_page(paginator, events_page_text: own_page_text)
    end

    pages.each_with_index do |page, index|
      page[:show_report_header] = @display_header_on_all_pages || index.zero?
      page[:number] = "Página #{index + 1} de #{pages.size}"
    end

    pages
  end

  def empty_page(paginator, events_page_text: nil)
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
      events_page_text: events_page_text,
      footer_height: paginator.footer_height
    }
  end

  def build_paginator(extra_school_events_band:)
    AttendanceRecordReportPaginator.new(
      display_header_on_all_pages: @display_header_on_all_pages,
      show_percentage: @show_percentage_on_attendance,
      show_total_absences: @show_total_absences,
      second_teacher_signature: @second_teacher_signature,
      dependence_note: @any_student_with_dependence,
      extra_school_events_band: extra_school_events_band,
      report_header_layout: header_layout
    )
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

    # Acumulado do período até o fim do bloco: no último bloco, é o total de faltas do período.
    students.each do |student_enrollment_classroom_id, student_row|
      student_row[:total_absences] = @total_absences[student_enrollment_classroom_id]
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
      student_row[:dependence] ||= student_has_dependence?(student_enrollment, daily_frequency)
      student_row[:sequence] ||= student_enrollment_classroom.sequence if @show_inactive_enrollments
      @any_student_with_dependence ||= student_row[:dependence]

      if @show_percentage_on_attendance
        student_row[:frequency_percentage] = @frequency_percentages[student_enrollment.id]
      end

      absences = absences_for(student_frequency)
      student_row[:absences] += absences
      @total_absences[student_enrollment_classroom.id] += absences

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
      dependence: false,
      sequence: nil,
      absences: 0,
      total_absences: 0,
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

  # Mesmas regras do DailyFrequencyStudent#to_s, com o caractere de presença lido uma vez por relatório:
  # o dicionário de termos vem do cache em disco, caro demais para consultar a cada célula.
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

  def extra_school_events
    @extra_school_events ||= AttendanceRecordExtraSchoolEvents.new(
      school_calendar: @school_calendar,
      start_at: @start_at,
      end_at: @end_at
    )
  end
end
