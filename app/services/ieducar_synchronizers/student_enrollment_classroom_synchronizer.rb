class StudentEnrollmentClassroomSynchronizer < BaseSynchronizer
  MAX_RETRIES = 3

  def synchronize!
    update_student_enrollment_classrooms(
      HashDecorator.new(
        api.fetch(
          ano: year,
          escola: unity_api_code
        )['enturmacoes']
      )
    )
  rescue IeducarApi::Base::ApiError => error
    synchronization.mark_as_error!(error.message)
  end

  private

  def api_class
    IeducarApi::StudentEnrollmentClassrooms
  end

  def update_student_enrollment_classrooms(student_enrollment_classrooms)
    return if student_enrollment_classrooms.blank?

    preload_classrooms(student_enrollment_classrooms.map(&:turma_id).compact)
    preload_grades(student_enrollment_classrooms.map(&:serie_id).compact)
    preload_student_enrollments(student_enrollment_classrooms.map(&:matricula_id).compact)

    changed_student_enrollment_classrooms = []

    student_enrollment_classrooms.each do |student_enrollment_classroom_record|
      classroom_id = classroom(student_enrollment_classroom_record.turma_id).try(:id)
      grade_id = grade(student_enrollment_classroom_record.serie_id).try(:id)
      student_enrollment = student_enrollment(student_enrollment_classroom_record.matricula_id)
      student_enrollment_classroom = StudentEnrollmentClassroom.find_by(
        api_code: student_enrollment_classroom_record.id
      )

      if student_enrollment.nil? || student_enrollment.discarded?
        student_enrollment_classroom&.discard

        next
      end

      retries = 0

      begin
        StudentEnrollmentClassroom.with_discarded.find_or_initialize_by(
          api_code: student_enrollment_classroom_record.id
        ).tap do |student_enrollment_classroom|
          student_enrollment_classroom.student_enrollment = student_enrollment
          student_enrollment_classroom.classrooms_grade_id = classrooms_grade(classroom_id, grade_id).try(:id)
          student_enrollment_classroom.classroom_code = student_enrollment_classroom_record.turma_id
          student_enrollment_classroom.joined_at = student_enrollment_classroom_record.data_entrada
          student_enrollment_classroom.left_at = student_enrollment_classroom_record.data_saida
          student_enrollment_classroom.changed_at = student_enrollment_classroom_record.updated_at

          if student_enrollment_classroom_record.deleted_at.nil?
            student_enrollment_classroom.sequence = business.generate_sequence(student_enrollment, student_enrollment_classroom, student_enrollment_classroom_record)
          end

          student_enrollment_classroom.index = student_enrollment_classroom_record.sequencial
          student_enrollment_classroom.show_as_inactive_when_not_in_date =
            student_enrollment_classroom_record.apresentar_fora_da_data
          student_enrollment_classroom.period = student_enrollment_classroom_record.turno_id

          if student_enrollment_classroom.changed?
            dates_changed = changes_in_dates?(student_enrollment_classroom)

            student_enrollment_classroom.save!

            if dates_changed
              remove_daily_note_students(
                student_enrollment_classroom,
                classroom_id,
                student_enrollment.student_id
              )
            end

            changed_student_enrollment_classrooms << [student_enrollment.student_id, classroom_id]
          end

          student_enrollment_classroom.entity_id = entity_id

          student_enrollment_classroom.discard_or_undiscard(student_enrollment_classroom_record.deleted_at.present?)
        end
      rescue ActiveRecord::RecordNotUnique => error
        # Dois workers com o mesmo api_code: quando o INSERT do segundo colide num índice único,
        # o retry reencontra a linha que o concorrente inseriu e vira UPDATE.
        # Quando a tabela já tem mais de uma linha com o mesmo api_code, o retry não resolve:
        # o find_or_initialize_by(api_code:) devolve sempre a mesma cópia, e dar a ela os dados
        # que outra cópia já tem colide em index_student_enrollment_classrooms_on_multiple_columns.
        # Esgotadas as tentativas, a enturmação fica sem atualizar e o lote segue: abortar aqui
        # deixaria sem sincronizar todas as enturmações seguintes do payload.
        retries += 1
        retry if retries <= MAX_RETRIES

        notify_skipped_student_enrollment_classroom(error, student_enrollment_classroom_record.id)
      end
    end

    delete_invalid_presence_records(changed_student_enrollment_classrooms)
  end

  def notify_skipped_student_enrollment_classroom(error, api_code)
    context = { api_code: api_code, entity_id: entity_id, synchronization_id: synchronization.id,
                year: year, unity_api_code: unity_api_code }
    message = "#{self.class.name}: enturmação não sincronizada depois de #{MAX_RETRIES} tentativas"

    Rails.logger.error("#{message} #{context.to_json}")
    Honeybadger.notify(error, context: context)
  end

  def changes_in_dates?(student_enrollment_classroom)
    student_enrollment_classroom.attribute_changed?("joined_at") || student_enrollment_classroom.attribute_changed?("left_at")
  end

  def business
    @object ||= StudentEnrollmentClassroomBusinesses.new
  end

  def delete_invalid_presence_records(changed_student_enrollment_classrooms)
    changed_student_enrollment_classrooms.uniq.each do |student_id, classroom_id|
      next if student_id.blank? || classroom_id.blank?

      DeleteInvalidPresenceRecordWorker.perform_in(
        1.second,
        entity_id,
        student_id,
        classroom_id
      )
    end
  end

  def remove_daily_note_students(student_enrollment_classroom, classroom_id, student_id)
    joined_at = student_enrollment_classroom.joined_at
    left_at = student_enrollment_classroom.left_at.blank? ? Date.current : student_enrollment_classroom.left_at

    return if student_id.blank? || classroom_id.blank?

    RemoveDailyNoteStudentsWorker.perform_in(
      1.second,
      entity_id,
      joined_at,
      left_at,
      student_id,
      classroom_id
    )
  end
end
