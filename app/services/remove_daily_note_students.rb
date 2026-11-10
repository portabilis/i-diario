class RemoveDailyNoteStudents

  def self.call(joined_at, left_at, student_id, classroom_id)
    new(joined_at, left_at, student_id, classroom_id).call
  end

  def initialize(joined_at, left_at, student_id, classroom_id)
    @joined_at = joined_at
    @left_at = left_at
    @student_id = student_id
    @classroom_id = classroom_id
  end

  def call
    avaliations = Avaliation.by_classroom_id(classroom_id).pluck(:id, :test_date).to_h
    daily_note_ids = DailyNote.where(avaliation_id: avaliations.keys).pluck(:id)
    daily_note_students = DailyNoteStudent.with_discarded
                                          .where(
                                            daily_note_id: daily_note_ids,
                                            student_id: student_id
                                          )

    indexed_daily_note_ids = daily_note_students.select { |dns| dns.kept? && dns.active? }.map(&:daily_note_id).to_set

    daily_note_students.each do |daily_note_student|
      avaliation_id = daily_note_student.daily_note.avaliation_id
      @date_avaliation = avaliations[avaliation_id].to_date

      next if daily_note_student.note.present? || daily_note_student.transfer_note_id.present?

      if student_inactive_in_date?
        daily_note_student.discard
        daily_note_student.active = false
      else
        undiscard_daily_note_student(daily_note_student, indexed_daily_note_ids)
      end
    end
  end

  def student_inactive_in_date?
    @date_avaliation < joined_at.to_date || @date_avaliation >= left_at.to_date
  end

  private

  # o índice único é parcial (active e não descartado): só colide a linha que volta com active gravado
  # verdadeiro num par que já tem outra linha indexada
  def undiscard_daily_note_student(daily_note_student, indexed_daily_note_ids)
    indexed_on_undiscard = daily_note_student.discarded? && daily_note_student.active?
    return if indexed_on_undiscard && indexed_daily_note_ids.include?(daily_note_student.daily_note_id)

    daily_note_student.undiscard
    indexed_daily_note_ids << daily_note_student.daily_note_id if daily_note_student.active?
    daily_note_student.active = true
  end

  attr_accessor :classroom_id, :student_id, :left_at, :joined_at
end
