class ExamRecordReportForm
  include ActiveModel::Model

  attr_accessor :unity_id,
                :classroom_id,
                :discipline_id,
                :school_calendar_step_id,
                :school_calendar_classroom_step_id,
                :teacher_id

  validates :unity_id,      presence: true
  validates :classroom_id,  presence: true
  validates :discipline_id, presence: true

  validate :discipline_must_be_taught_by_teacher
  validate :step_must_belong_to_classroom_calendar
  validate :must_have_daily_notes

  # O cabeçalho do relatório imprime o professor do perfil, então só entram as
  # disciplinas que ele leciona na turma.
  def self.teacher_disciplines(teacher_id, classroom_id)
    Discipline.includes(:knowledge_area)
              .by_teacher_and_classroom(teacher_id, classroom_id)
              .not_descriptor
              .ordered
  end

  def daily_notes
    return if step.blank?

    @daily_notes = DailyNote.by_unity_id(unity_id)
                            .by_classroom_id(classroom_id)
                            .by_discipline_id(discipline_id)
                            .by_test_date_between(step.start_at, step.end_at)
                            .order_by_avaliation_test_date
  end

  def recovery_lowest_notes?
    return if step.blank?

    @recovery_lowest_notes = AvaliationRecoveryLowestNote.by_unity_id(unity_id)
                                                         .by_classroom_id(classroom_id)
                                                         .by_discipline_id(discipline_id)
                                                         .by_step_id(classroom, step.id)
                                                         .exists?
  end

  def lowest_notes
    return if step.blank?

    lowest_notes = {}

    recovery_diary_record_students = RecoveryDiaryRecordStudent.by_student_id(student_ids)
                                                               .joins(:recovery_diary_record)
                                                               .merge(recovery_diary_records)

    recovery_diary_record_students.each do |recovery_diary_record|
      student_data = {recovery_diary_record.student_id => recovery_diary_record.score}
      lowest_notes = lowest_notes.merge(student_data)
    end

    lowest_notes
  end

  def daily_notes_classroom_steps
    return if classroom_step.blank?

    @daily_notes = DailyNote.by_unity_id(unity_id)
                            .by_classroom_id(classroom_id)
                            .by_discipline_id(discipline_id)
                            .by_test_date_between(classroom_step.start_at, classroom_step.end_at)
                            .order_by_avaliation_test_date
  end

  def info_students
    @student_enrollment_classrooms ||= StudentEnrollmentClassroomsRetriever.call(
      classrooms: classroom_id,
      disciplines: discipline_id,
      start_at: classroom_step.try(:start_at) || step.start_at,
      end_at: classroom_step.try(:end_at) || step.end_at,
      score_type: StudentEnrollmentScoreTypeFilters::NUMERIC,
      search_type: :by_date_range
    )
  end

  def filter_unique_students
    info_students.each_with_object({}) do |student, unique_students|
      student_id = student[:student].id
      unique_students[student_id] ||= student
    end.values
  end

  def student_ids
    info_students.map { |info| info[:student].id }
  end

  def step
    return if school_calendar_step_id.blank?

    @step ||= SchoolCalendarStep.find(school_calendar_step_id)
  end

  def classroom_step
    return if school_calendar_classroom_step_id.blank?

    @step ||=  SchoolCalendarClassroomStep.find(school_calendar_classroom_step_id)
  end

  def complementary_exams
    @complementary_exams ||= ComplementaryExam
      .by_unity_id(unity_id)
      .by_classroom_id(classroom_id)
      .by_discipline_id(discipline_id)
      .by_date_range((classroom_step || step).start_at, (classroom_step || step).end_at)
      .order(recorded_at: :asc)
  end

  def school_term_recoveries
    return [] unless GeneralConfiguration.current.show_school_term_recovery_in_exam_record_report?

    @school_term_recoveries ||= SchoolTermRecoveryDiaryRecord
      .includes(recovery_diary_record: :discipline)
      .by_unity_id(unity_id)
      .by_classroom_id(classroom_id)
      .by_discipline_id(discipline_id)
      .by_recorded_at((classroom_step || step).start_at..(classroom_step || step).end_at)
      .order(recorded_at: :asc)
  end

  # Turma com calendário próprio usa as etapas da turma; as demais, as etapas da escola.
  def classroom_steps?
    return @classroom_steps if defined?(@classroom_steps)

    @classroom_steps = steps_fetcher.step_type == StepTypes::CLASSROOM
  end

  def classroom
    @classroom ||= Classroom.find_by(id: classroom_id)
  end

  private

  def steps_fetcher
    @steps_fetcher ||= StepsFetcher.new(classroom)
  end

  def step_attribute
    classroom_steps? ? :school_calendar_classroom_step_id : :school_calendar_step_id
  end

  def other_step_attribute
    classroom_steps? ? :school_calendar_step_id : :school_calendar_classroom_step_id
  end

  # Os ids de etapa da escola e de etapa da turma não se misturam: a etapa precisa ser
  # do calendário que a turma escolhida segue.
  def step_must_belong_to_classroom_calendar
    return if classroom.blank?

    step_id = public_send(step_attribute)

    if step_id.blank? && public_send(other_step_attribute).blank?
      errors.add(step_attribute, :blank)
    elsif !step_belongs_to_classroom_calendar?(step_id)
      errors.add(step_attribute, :not_belongs_to_classroom_calendar)
    end
  end

  def step_belongs_to_classroom_calendar?(step_id)
    public_send(other_step_attribute).blank? && steps_fetcher.step_by_id(step_id).present?
  end

  def discipline_must_be_taught_by_teacher
    return if classroom_id.blank? || discipline_id.blank?
    return if self.class.teacher_disciplines(teacher_id, classroom_id).exists?(discipline_id)

    errors.add(:discipline_id, :not_taught_by_teacher)
  end

  def must_have_daily_notes
    return if errors.present?

    notes = classroom_steps? ? daily_notes_classroom_steps : daily_notes

    if notes.count == 0
      errors.add(:daily_notes, :must_have_daily_notes)
    end
  end

  def recovery_diary_records
    RecoveryDiaryRecord.by_discipline_id(discipline_id)
                       .by_classroom_id(classroom_id)
                       .joins(:students, :avaliation_recovery_lowest_note)
                       .merge(AvaliationRecoveryLowestNote.by_step_id(classroom, step.id))
  end
end
