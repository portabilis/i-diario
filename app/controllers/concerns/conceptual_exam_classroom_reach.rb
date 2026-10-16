module ConceptualExamClassroomReach
  extend ActiveSupport::Concern

  private

  # A feature `conceptual_exams` autoriza a tela, não uma turma. O alcance por turma é o
  # mesmo do seletor de perfil: administrador escolhe qualquer unidade, servidor fica na
  # unidade do papel atual e professor nas turmas do vínculo em teacher_discipline_classrooms,
  # que é a fonte de autorização de lançamento.
  def authorize_conceptual_exam_classroom(classroom_id)
    return if current_user.administrator?
    return if reachable_classrooms.exists?(id: classroom_id)

    raise Pundit::NotAuthorizedError
  end

  def reachable_classrooms
    return Classroom.by_unity_id(current_user.current_user_role.unity_id) if current_user.employee?

    Classroom.by_teacher_id(current_teacher_id)
  end
end
