# Percentual de frequência de cada matrícula no registro de frequência (coluna "Freq."), indexado pelo id
# da matrícula. Os dias considerados são os das frequências em que o aluno estava enturmado na turma, a
# divisão é inteira e a falta justificada não conta quando a configuração não envia falta justificada.
class AttendanceRecordFrequencyPercentage
  def self.call(daily_frequencies:, enrollment_classrooms:, classroom_id:, do_not_send_justified_absence:)
    new(
      daily_frequencies: daily_frequencies,
      enrollment_classrooms: enrollment_classrooms,
      classroom_id: classroom_id,
      do_not_send_justified_absence: do_not_send_justified_absence
    ).call
  end

  def initialize(daily_frequencies:, enrollment_classrooms:, classroom_id:, do_not_send_justified_absence:)
    @daily_frequencies = daily_frequencies
    @enrollment_classrooms = enrollment_classrooms
    @classroom_id = classroom_id
    @do_not_send_justified_absence = do_not_send_justified_absence
  end

  def call
    return {} if @daily_frequencies.empty? || student_enrollment_ids.empty?

    absences_by_enrollment.each_with_object({}) do |(student_enrollment_id, data), percentages|
      count_days = data[:count_days].to_i

      percentages[student_enrollment_id] =
        if count_days.positive?
          "#{100 - ((data[:absences].to_i * 100) / count_days)}%"
        else
          '100%'
        end
    end
  end

  private

  # Só entram as matrículas com alguma falta em dia contado; as demais ficam sem percentual calculado.
  def absences_by_enrollment
    enrollment_by_student_and_date = build_enrollment_by_student_and_date
    inactive_dates = build_inactive_dates
    absences = {}
    counted_days_by_student = Hash.new(0)

    @daily_frequencies.each do |daily_frequency|
      daily_frequency.students.each do |daily_frequency_student|
        student_id = daily_frequency_student.student_id
        student_enrollment_id = enrollment_by_student_and_date[student_id].try(:[], daily_frequency.frequency_date)
        next if student_id.blank? || student_enrollment_id.nil?

        count_day = !inactive_dates[student_enrollment_id].try(:include?, daily_frequency.frequency_date)
        counted_days_by_student[student_id] += 1 if count_day

        if !daily_frequency_student.present && count_day
          absences[student_enrollment_id] ||= { absences: 0, count_days: 0 }
          absences[student_enrollment_id][:absences] += 1 if counts_absence?(daily_frequency_student)
        end

        next unless absences[student_enrollment_id]

        absences[student_enrollment_id][:count_days] = counted_days_by_student[student_id]
      end
    end

    absences
  end

  def counts_absence?(daily_frequency_student)
    !(@do_not_send_justified_absence && daily_frequency_student.absence_justification_student_id.present?)
  end

  def student_enrollment_ids
    @student_enrollment_ids ||= @enrollment_classrooms.map do |enrollment_classroom|
      enrollment_classroom[:student_enrollment].id
    end
  end

  def frequency_dates
    @frequency_dates ||= @daily_frequencies.map(&:frequency_date).uniq
  end

  # Mapeia, por aluno e data, a matrícula vigente. Considera todas as enturmações do aluno na turma (não
  # apenas as listadas no relatório) e, havendo mais de uma vigente na data, vale a última pela ordem de entrada.
  def build_enrollment_by_student_and_date
    student_ids = @daily_frequencies.flat_map(&:students).map(&:student_id).uniq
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

      frequency_dates.each do |date|
        next if date < joined_at || (left_at.present? && date >= left_at)

        (enrollment_by_student_and_date[student_enrollment.student_id] ||= {})[date] = student_enrollment.id
      end
    end

    enrollment_by_student_and_date
  end

  # Datas em que a matrícula não está coberta por nenhuma das enturmações listadas. Enturmação sem data de
  # saída é considerada vigente até o fim do ano corrente.
  def build_inactive_dates
    covered_dates = Hash.new { |hash, key| hash[key] = Set.new }

    @enrollment_classrooms.each do |enrollment_classroom|
      student_enrollment_classroom = enrollment_classroom[:student_enrollment_classroom]
      joined_at = student_enrollment_classroom.joined_at.to_date
      left_at = student_enrollment_classroom.left_at
      left_at = left_at.empty? ? Date.current.end_of_year : left_at.to_date

      frequency_dates.each do |date|
        covered_dates[enrollment_classroom[:student_enrollment].id] << date if date >= joined_at && date < left_at
      end
    end

    student_enrollment_ids.uniq.each_with_object({}) do |student_enrollment_id, inactive_dates|
      uncovered = frequency_dates.reject { |date| covered_dates[student_enrollment_id].include?(date) }

      inactive_dates[student_enrollment_id] = Set.new(uncovered) if uncovered.any?
    end
  end
end
