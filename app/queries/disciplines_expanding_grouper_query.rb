# A agrupadora da área do conhecimento representa a área inteira: o lançamento da área pode estar
# nela ou nas disciplinas reais da área, e as consultas por disciplina precisam alcançar as duas.
# Disciplina que não é agrupadora vale só por ela mesma.
class DisciplinesExpandingGrouperQuery
  def initialize(discipline_ids)
    @discipline_ids = discipline_ids
  end

  def ids
    Discipline.where(id: discipline_ids)
              .or(Discipline.where(knowledge_area_id: grouper_knowledge_area_ids))
              .pluck(:id)
  end

  private

  attr_accessor :discipline_ids

  def grouper_knowledge_area_ids
    Discipline.where(id: discipline_ids, grouper: true).select(:knowledge_area_id)
  end
end
