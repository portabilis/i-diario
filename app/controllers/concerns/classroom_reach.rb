module ClassroomReach
  extend ActiveSupport::Concern

  # Recusa do professor fora do vínculo com a turma. A mensagem é a mesma para a turma que
  # nunca foi dele e para a do vínculo encerrado: distinguir os dois diria se o vínculo existiu.
  class TeacherWithoutLink < Pundit::NotAuthorizedError; end

  included do
    rescue_from TeacherWithoutLink, with: :teacher_without_link
  end

  private

  # A feature autoriza a tela, não uma turma. O alcance por turma é o mesmo do
  # seletor de perfil: administrador escolhe qualquer unidade, servidor fica na
  # unidade do papel atual e professor nas turmas do vínculo em teacher_discipline_classrooms,
  # que é a fonte de autorização de lançamento.
  def authorize_classroom_reach(classroom_id)
    return if current_user.administrator?
    return if reachable_classrooms.exists?(id: classroom_id)
    raise TeacherWithoutLink if current_user.teacher?

    raise Pundit::NotAuthorizedError
  end

  # O lote vem da requisição e pode misturar turmas: cada turma do conjunto precisa estar no alcance
  def authorize_each_classroom_reach(records)
    records.distinct.pluck(:classroom_id).each do |classroom_id|
      authorize_classroom_reach(classroom_id)
    end
  end

  def reachable_classrooms
    return Classroom.by_unity_id(current_user.current_user_role.unity_id) if current_user.employee?

    Classroom.by_teacher_id(current_teacher_id)
  end

  def teacher_without_link
    flash[:error] = t('pundit.classroom_reach.teacher_without_link')
    redirect_to(root_path)
  end
end
