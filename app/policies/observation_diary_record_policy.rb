# Alcance sobre o registro do Diário de observações: a feature autoriza a tela, não o registro.
# Administrador alcança qualquer registro, servidor os das turmas da unidade do papel atual e
# professor o próprio registro ou o da turma e disciplina em que tem vínculo ativo em
# teacher_discipline_classrooms, que é a fonte de autorização do lançamento.
# edit? e destroy? delegam para update? na ApplicationPolicy.
class ObservationDiaryRecordPolicy < ApplicationPolicy
  def update?
    super && record_in_reach?
  end

  private

  def record_in_reach?
    return true if user.admin? || user.administrator?
    return employee_in_reach? if user.employee?

    teacher_in_reach?
  end

  def employee_in_reach?
    record.classroom&.unity_id == user.current_user_role.unity_id
  end

  def teacher_in_reach?
    teacher_id = user.current_teacher&.id

    teacher_id.present? && (record_owner?(teacher_id) || teacher_linked_to_record?(teacher_id))
  end

  # TeacherRelationable declara attr_accessor :teacher_id, que encobre a coluna até a validação:
  # o dono gravado no registro se lê pelo atributo, não pelo método
  def record_owner?(teacher_id)
    record[:teacher_id] == teacher_id
  end

  # Registro sem disciplina, aceito em lançamento antigo, só se alcança pelo vínculo com a turma
  def teacher_linked_to_record?(teacher_id)
    links = TeacherDisciplineClassroom.by_teacher_id(teacher_id).by_classroom(record.classroom_id)
    links = links.by_discipline_id(record.discipline_id) if record.discipline_id.present?

    links.exists?
  end
end
