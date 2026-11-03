class GradesSynchronizer < BaseSynchronizer
  def synchronize!
    # A API devolve uma linha por escola que oferta a série, com o mesmo id e
    # apenas o updated_at diferente; ficar com a primeira não perde dado.
    update_grades(
      HashDecorator.new(
        api.fetch['series']
      ).uniq(&:id)
    )
  end

  private

  def api_class
    IeducarApi::Grades
  end

  def update_grades(grades)
    preload_courses(grades.map(&:curso_id).compact)
    preload_grades(grades.map(&:id))

    grades.each do |grade_record|
      course = course(grade_record.curso_id)

      next if course.blank?

      (
        grade(grade_record.id) ||
        Grade.new(api_code: grade_record.id)
      ).tap do |grade|
        grade.description = grade_record.nome
        grade.course = course
        grade.save! if grade.changed?

        grade.discard_or_undiscard(grade_record.deleted_at.present?)
      end
    end
  end
end
