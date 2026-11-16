# Na área do conhecimento que agrupa descritores, o perfil aponta para a agrupadora, que só existe
# no i-Diário. Nota e parecer por disciplina são lançados nas disciplinas reais da área, as que o
# i-Educar recebe, e a agrupadora vale como a área inteira nas listagens.
module GrouperAreaDisciplines
  extend ActiveSupport::Concern

  private

  def current_user_posting_discipline
    current_user_discipline unless current_user_discipline&.grouper?
  end

  def current_user_disciplines_expanding_grouper
    Discipline.where(id: expanded_discipline_ids(current_user_discipline&.id)).ordered
  end

  # O select do filtro mantém a disciplina escolhida; a consulta leva a área inteira quando ela é a agrupadora
  def filter_params_expanding_grouper(filter_name = :by_discipline_id)
    filter = params[:filter]
    return params if filter.blank?

    discipline_id = filter[filter_name]
    return params if discipline_id.blank? || discipline_id == Select2Input::EMPTY_ELEMENT_ID

    discipline_ids = expanded_discipline_ids(discipline_id)
    return params if discipline_ids.empty?

    params.merge(filter: filter.merge(filter_name => discipline_ids))
  end

  def expanded_discipline_ids(discipline_ids)
    DisciplinesExpandingGrouperQuery.new(discipline_ids).ids
  end
end
