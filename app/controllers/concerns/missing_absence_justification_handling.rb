# O id do vínculo com a justificativa de falta vem de um campo oculto calculado na abertura da tela
# de frequência. A justificativa pode ser excluída antes do salvamento, em outra sessão ou por outra
# rotina, e gravar o id antigo viola a chave estrangeira de daily_frequency_students, derrubando a
# transação inteira. O -1 é o marcador de "justificar agora", tratado por cada tela antes deste ponto.
module MissingAbsenceJustificationHandling
  extend ActiveSupport::Concern

  private

  def missing_absence_justification_student_ids(absence_justification_student_ids)
    sent_ids = absence_justification_student_ids.map(&:to_i).select(&:positive?).uniq
    return [] if sent_ids.empty?

    sent_ids - AbsenceJustificationsStudent.with_kept_absence_justification.where(id: sent_ids).pluck(:id)
  end

  def warn_students_without_absence_justification(student_ids, classroom_id)
    return if student_ids.empty?

    context = "classroom_id=#{classroom_id} student_ids=#{student_ids.join(',')}"
    Rails.logger.warn("Justificativa de falta inexistente removida do lançamento: #{context}")

    student_names = escaped_student_names(student_ids)
    return if student_names.empty?

    flash[:warning] = t(
      'daily_frequencies.students_without_absence_justification',
      students: student_names.join(', ')
    )
  end

  # O aluno descartado pode continuar na grade da frequência, então o nome dele também entra.
  # O BootstrapFlashHelper injeta a mensagem com raw, e o nome do aluno vem do i-Educar.
  def escaped_student_names(student_ids)
    Student.with_discarded.where(id: student_ids).order(:name).map do |student|
      ERB::Util.html_escape(student_name_for_warning(student))
    end
  end

  # A célula da tabela de frequência mostra o nome social e, abaixo, o nome de registro; numa lista
  # separada por vírgulas esse formato de duas linhas não deixa claro onde um aluno termina e o
  # outro começa, então os dois nomes vão na mesma linha.
  def student_name_for_warning(student)
    return student.name if student.social_name.blank?

    "#{student.social_name} (#{student.name})"
  end
end
