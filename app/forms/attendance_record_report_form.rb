class AttendanceRecordReportForm
  include ActiveModel::Model

  attr_accessor :unity_id,
                :classroom_id,
                :period,
                :discipline_id,
                :class_numbers,
                :start_at,
                :end_at,
                :school_calendar_year,
                :current_teacher_id,
                :school_calendar,
                :second_teacher_signature

  validates :start_at, presence: true, date: true, timeliness: {
    on_or_before: :end_at, type: :date, on_or_before_message: I18n.t('errors.messages.on_or_before_message')
  }
  validates :end_at, presence: true, date: true, timeliness: {
    on_or_after: :start_at, type: :date, on_or_after_message: I18n.t('errors.messages.on_or_after_message')
  }
  validates :unity_id, presence: true
  validates :classroom_id, presence: true
  validates :period, presence: true
  validates :discipline_id, presence: true, unless: :global_absence?
  validates :class_numbers, presence: true, unless: :global_absence?
  validates :start_at, presence: true
  validates :end_at, presence: true
  validates :school_calendar_year, presence: true
  validates :school_calendar, presence: true
  validate :must_have_daily_frequencies
  validate :must_have_displayable_school_days

  def daily_frequencies
    @daily_frequencies ||= fetch_daily_frequencies
  end

  def fetch_daily_frequencies
    DailyFrequencyQuery.call(
      classroom_id: classroom_id,
      period: period,
      frequency_date: start_at..end_at,
      discipline_id: !global_absence? && discipline_id,
      class_numbers: !global_absence? && class_numbers
    ).group_by(&:frequency_date).map do |frequency_date, frequencies|
      if frequencies.map(&:class_number).uniq.size > 1
        frequencies
      else
        daily_frequency = frequencies.find { |f| f.period == Periods::FULL.to_i }
        daily_frequency || frequencies.first
      end
    end.flatten
  end

  def school_calendar_events
    return @school_calendar_events if @school_calendar_events

    events_by_day = {}
    events = school_calendar.events
                            .events_to_report
                            .by_date_between(start_at, end_at)
                            .all_events_for_classroom(classroom)
                            .where(
                              SchoolCalendarEvent.arel_table[:discipline_id].eq(nil).or(
                                SchoolCalendarEvent.arel_table[:discipline_id].eq(discipline_id)
                              )
                            )
                            .ordered

    events.each do |event|
      (event.start_date..event.end_date).each do |date|
        event_data = {
          date: date,
          legend: event.legend,
          description: event.description,
          type: event.event_type,
          coverage: event.coverage
        }

        # Mantém apenas o evento mais específico por data
        if events_by_day[date].nil? || more_specific_event?(event_data, events_by_day[date])
          events_by_day[date] = event_data
        end
      end
    end

    @school_calendar_events = events_by_day.values
  end

  def more_specific_event?(new_event, existing_event)
    priority = {
      'by_classroom' => 4,
      'by_grade' => 3,
      'by_course' => 2,
      'by_unity' => 1
    }

    new_priority = priority[new_event[:coverage]] || 0
    existing_priority = priority[existing_event[:coverage]] || 0

    new_priority > existing_priority
  end

  def enrollment_classrooms_list
    adjusted_period = period != Periods::FULL ? period : nil

    @enrollment_classrooms_list ||= StudentEnrollmentClassroomsRetriever.call(
      classrooms: classroom_id,
      disciplines: discipline_id,
      start_at: start_at,
      end_at: end_at,
      search_type: :by_date_range,
      show_inactive: false,
      period: adjusted_period
    )
  end

  private

  def global_absence?
    frequency_type_definer = FrequencyTypeDefiner.new(classroom, teacher, year: classroom.year)
    frequency_type_definer.define!
    frequency_type_definer.frequency_type == FrequencyTypes::GENERAL
  end

  def must_have_daily_frequencies
    return if errors.present?

    errors.add(:daily_frequencies, :must_have_daily_frequencies) if daily_frequencies.count.zero?
  end

  # Com a ocultação de dias não letivos ligada, o relatório fica sem nenhuma coluna quando todo dia do período
  # tem evento não letivo: o evento não é impresso e as frequências lançadas nele são descartadas pelo relatório.
  def must_have_displayable_school_days
    return if errors.present?
    return unless hide_no_school_events?
    return if report_has_displayable_column?

    errors.add(:daily_frequencies, :must_have_displayable_school_days)
  end

  def report_has_displayable_column?
    events = school_calendar_events
    return true if events.any? { |event| event[:type] != EventTypes::NO_SCHOOL }

    no_school_dates = events.map { |event| event[:date] }
    frequency_dates = daily_frequencies.map { |daily_frequency| daily_frequency.frequency_date.to_date }

    (frequency_dates - no_school_dates).any?
  end

  def hide_no_school_events?
    GeneralConfiguration.current.hide_no_school_events_on_attendance_record_report
  end

  def classroom
    Classroom.find(@classroom_id)
  end

  def teacher
    Teacher.find(@current_teacher_id)
  end
end
