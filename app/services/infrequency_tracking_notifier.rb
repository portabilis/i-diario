class InfrequencyTrackingNotifier
  # Limiares da régua de faltas; obrigatórios só com o aviso ligado (ver GeneralConfiguration)
  INFREQUENCY_THRESHOLDS = %i[
    max_consecutive_absence_days
    max_alternate_absence_days
    days_to_consider_alternate_absences
  ].freeze

  def self.notify!
    new.notify!
  end

  def notify!
    return unless infrequency_tracking_configured?
    return if users_to_notify.blank?

    classrooms_with_absences.each do |classroom|
      school_dates = school_dates(end_at, classroom)
      start_at = school_dates.first

      students_with_absences(classroom.id, start_at).each do |student_id|
        InfrequencyTrackingTypes.list.each do |type|
          next if school_dates.empty?

          start_at = school_dates.first
          last_notification_date = last_notification_date(classroom.id, student_id, type) || start_at
          start_at = last_notification_date < start_at ? start_at : last_notification_date
          unique_daily_frequency_students = students_with_absences_query(start_at).by_student_id(student_id)
          absence_dates = unique_daily_frequency_students.map(&:frequency_date).sort

          notify_student_by_type(student_id, classroom, start_at, school_dates, absence_dates, type)
        end
      end
    end

    update_infrequency_tracking_materialized_views
  end

  private

  def general_configuration
    @general_configuration ||= GeneralConfiguration.current
  end

  def infrequency_tracking_configured?
    return false unless general_configuration.notify_consecutive_or_alternate_absences

    missing_thresholds = INFREQUENCY_THRESHOLDS.select do |threshold|
      general_configuration.public_send(threshold).blank?
    end
    return true if missing_thresholds.empty?

    Rails.logger.warn(
      "InfrequencyTrackingNotifier: aviso de faltas ligado sem os limiares #{missing_thresholds.join(', ')} " \
      "no banco #{ActiveRecord::Base.connection_config[:database]}; nenhuma notificação foi gerada"
    )

    false
  end

  def school_calendar(classroom)
    StepsFetcher.new(classroom).school_calendar
  end

  def end_at
    @end_at ||= Date.yesterday
  end

  def students_with_absences_query(start_at = nil)
    start_at ||= Date.current.beginning_of_year

    UniqueDailyFrequencyStudent.frequency_date_between(start_at, end_at)
                               .where(present: false)
  end

  def classrooms_with_absences
    @classrooms_with_absences ||= Classroom.where(
      id: students_with_absences_query.select(:classroom_id).distinct
    )
  end

  def students_with_absences(classroom_id, start_at)
    student_ids = students_with_absences_query(start_at).by_classroom_id(classroom_id).pluck(:student_id).uniq
    return student_ids if student_ids.empty?

    active_enrollments = active_enrollment_pairs(student_ids)
    absences = absence_pairs(student_ids, start_at)

    enrolled_here = students_enrolled_in(active_enrollments, classroom_id)
    with_absence_in_active_classroom = students_with_absence_in_active_classroom(active_enrollments, absences)
    most_recent_absence_classroom = most_recent_absence_classroom_by_student(absences)

    student_ids.select do |student_id|
      enrolled_here.include?(student_id) ||
        # Sem turma atual que dispare (transferido sem falta na turma nova, ou limbo): notifica
        # apenas a turma da falta mais recente, para não notificar várias origens passadas.
        (with_absence_in_active_classroom.exclude?(student_id) &&
          most_recent_absence_classroom[student_id] == classroom_id)
    end
  end

  def students_enrolled_in(active_enrollments, classroom_id)
    active_enrollments.select { |_student_id, id| id == classroom_id }.map(&:first).to_set
  end

  def students_with_absence_in_active_classroom(active_enrollments, absences)
    (active_enrollments & absences).map(&:first).to_set
  end

  def most_recent_absence_classroom_by_student(absences)
    absences.each_with_object({}) { |(student_id, id), hash| hash[student_id] = id }
  end

  def active_enrollment_pairs(student_ids)
    StudentEnrollmentClassroom.by_date(end_at)
                              .joins(classrooms_grade: :classroom)
                              .joins(student_enrollment: :student)
                              .where(students: { id: student_ids })
                              .where(student_enrollments: { active: IeducarBooleanState::ACTIVE })
                              .pluck('students.id', 'classrooms_grades.classroom_id')
  end

  def absence_pairs(student_ids, start_at)
    students_with_absences_query(start_at)
      .where(student_id: student_ids)
      .order(:frequency_date)
      .pluck(:student_id, :classroom_id)
  end

  def last_notification_date(classroom_id, student_id, type)
    InfrequencyTracking.by_classroom_id(classroom_id)
                       .by_student_id(student_id)
                       .by_notification_type(type)
                       .select('MAX(notification_date) AS notification_date')[0]
                       .notification_date
  end

  def school_dates(end_at, classroom)
    days = general_configuration.days_to_consider_alternate_absences
    school_dates = []

    classroom.grade_ids.each do |grade|
      school_dates << SchoolDayChecker.new(school_calendar(classroom), end_at, grade, classroom.id, nil)
                                      .school_dates_since(end_at, days)
                                      .sort
    end

    school_dates.flatten
  end

  def consecutive_school_dates(school_dates)
    max_days = general_configuration.max_consecutive_absence_days

    school_dates.reverse.slice(0, max_days)
  end

  def consecutive_absences?(school_dates, absence_dates)
    max_days = general_configuration.max_consecutive_absence_days
    consecutive_absences = absence_dates.uniq.reverse.slice(0, max_days)

    consecutive_school_dates(school_dates) == consecutive_absences
  end

  def alternating_absences?(absence_dates)
    max_days = general_configuration.max_alternate_absence_days

    absence_dates.uniq.count >= max_days
  end

  def create_infrequency_tracking(student_id, classroom_id, notification_data, infrequency_tracking_type)
    infrequency_tracking = InfrequencyTracking.create!(
      student_id: student_id,
      classroom_id: classroom_id,
      notification_date: Date.current,
      notification_data: notification_data,
      notification_type: infrequency_tracking_type
    )

    send_notification(infrequency_tracking, infrequency_tracking_type)
  end

  def send_notification(infrequency_tracking, type)
    SystemNotificationCreator.create!(
      source: infrequency_tracking,
      title: I18n.t('infrequency_tracking_notifier.title'),
      description: description_by_type(infrequency_tracking, type),
      users: users_to_notify(infrequency_tracking.classroom.unity_id)
    )
  end

  def description_by_type(infrequency_tracking, type)
    student = infrequency_tracking.student.name
    unity = infrequency_tracking.classroom.unity.name
    classroom = infrequency_tracking.classroom.description

    absences = case type
               when InfrequencyTrackingTypes::CONSECUTIVE_ABSENCES
                 general_configuration.max_consecutive_absence_days
               when InfrequencyTrackingTypes::ALTERNATING_ABSENCES
                 general_configuration.max_alternate_absence_days
               end

    I18n.t(
      "infrequency_tracking_notifier.description.#{type}",
      student: student,
      unity: unity,
      classroom: classroom,
      absences: absences
    )
  end

  def users_to_notify(unity_id = nil)
    User.joins(:user_roles)
        .where(user_roles: {
                 role_id: RolePermission
                             .where(feature: :infrequency_trackings, permission: :change)
                             .select(:role_id)
               })
        .where('user_roles.unity_id IS NULL OR user_roles.unity_id = ?', unity_id)
  end

  def need_send_notification?(type, school_dates, absence_dates)
    return alternating_absences?(absence_dates) if type == InfrequencyTrackingTypes::ALTERNATING_ABSENCES

    consecutive_absences?(school_dates, absence_dates)
  end

  def absences_by_teacher(unique_daily_frequency_students, teacher_id)
    unique_daily_frequency_students.by_teacher_id(teacher_id)
                                   .pluck(:frequency_date)
                                   .map(&:to_s)
                                   .sort
  end

  def unique_daily_frequency_students_by_type(type, start_at, student_id, school_dates)
    if type == InfrequencyTrackingTypes::CONSECUTIVE_ABSENCES
      students_with_absences_query(
        consecutive_school_dates(school_dates).last
      ).by_student_id(student_id)
    else
      students_with_absences_query(start_at).by_student_id(student_id)
    end
  end

  def notify_student_by_type(student_id, classroom, start_at, school_dates, absence_dates, type)
    return unless need_send_notification?(type, school_dates, absence_dates)

    unique_daily_frequency_students = unique_daily_frequency_students_by_type(
      type,
      start_at,
      student_id,
      school_dates
    )

    notification_data = []
    teacher_ids = unique_daily_frequency_students.map(&:absences_by).flatten.uniq

    teacher_ids.each do |teacher_id|
      absences = absences_by_teacher(unique_daily_frequency_students, teacher_id)

      notification_data << { teacher_id: teacher_id, absences: absences }
    end

    create_infrequency_tracking(
      student_id,
      classroom.id,
      notification_data,
      type
    )
  end

  def update_infrequency_tracking_materialized_views
    database = ActiveRecord::Base.connection_config[:database]

    UpdateInfrequencyTrackingMaterializedViewsWorker.perform_in(1.second, database)
  end
end
