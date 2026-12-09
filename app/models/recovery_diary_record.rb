class RecoveryDiaryRecord < ActiveRecord::Base
  include Audit
  include ColumnsLockable
  include TeacherRelationable

  not_updatable only: [:classroom_id, :discipline_id]
  teacher_relation_columns only: [:classroom, :discipline]

  acts_as_copy_target

  audited
  has_associated_audits

  belongs_to :unity
  belongs_to :classroom, -> { includes(:classrooms_grades) }
  belongs_to :discipline

  has_many :students, -> { includes(:student).ordered },
    class_name: 'RecoveryDiaryRecordStudent',
    dependent: :destroy

  accepts_nested_attributes_for :students, allow_destroy: true

  has_one :school_term_recovery_diary_record, dependent: :destroy
  has_one :final_recovery_diary_record, dependent: :destroy
  has_one :avaliation_recovery_diary_record, dependent: :destroy
  has_one :avaliation_recovery_lowest_note, dependent: :destroy

  scope :by_teacher_id,
        lambda { |teacher_id|
          joins(discipline: :teacher_discipline_classrooms)
            .where(teacher_discipline_classrooms: { teacher_id: teacher_id })
            .distinct
        }

  scope :by_classroom_id, lambda { |classroom_id| where(classroom_id: classroom_id) }
  scope :by_unity_id, lambda { |unity_id| where(unity_id: unity_id) }
  scope :by_discipline_id, lambda { |discipline_id| where(discipline_id: discipline_id) }
  scope :by_student_id, lambda { |student_id| joins(:students).where(recovery_diary_record_students: { student_id: student_id }) }
  scope :by_recorded_at_between, lambda { |start_at, end_at|
    where(arel_table[:recorded_at].gteq(start_at)).where(arel_table[:recorded_at].lteq(end_at))
  }

  validates_date :recorded_at
  validates :unity, presence: true
  validates :classroom, presence: true
  validates :discipline, presence: true
  validates :recorded_at, presence: true, school_calendar_day: true, posting_date: true
  validates_associated :students

  validate :at_least_one_assigned_student
  validate :recorded_at_must_be_less_than_or_equal_to_today

  before_validation :self_assign_to_students

  before_destroy :destroy_students_including_discarded

  attr_accessor :creator_type

  def school_calendar
    CurrentSchoolCalendarFetcher.new(unity, classroom, classroom.try(:year)).fetch
  end

  def test_date
    recorded_at
  end

  def enrolled_student_ids_on_recorded_at
    return Set.new if classroom_id.blank? || recorded_at.blank?

    @enrolled_student_ids_on_recorded_at ||=
      StudentEnrollment.by_classroom(classroom_id)
                       .by_date(recorded_at)
                       .joins(:student)
                       .pluck('students.id')
                       .to_set
  end

  private

  def at_least_one_assigned_student
    errors.add(:students, :at_least_one_assigned_student) if students.reject(&:marked_for_destruction?).empty?
  end

  def recorded_at_must_be_less_than_or_equal_to_today
    return unless recorded_at

    if recorded_at > Time.zone.today
      errors.add(:recorded_at, :recorded_at_must_be_less_than_or_equal_to_today)
    end
  end

  def self_assign_to_students
    students.each { |student| student.recovery_diary_record = self }
  end

  # A associação students herda o default_scope kept e o join com students, então o
  # dependent: :destroy não alcança linhas descartadas e a FK barra a exclusão da recuperação.
  # A consulta vai pela classe e pelo escopo da FK para não passar pelo join.
  def destroy_students_including_discarded
    RecoveryDiaryRecordStudent.with_discarded.by_recovery_diary_record_id(id).destroy_all
  end
end
