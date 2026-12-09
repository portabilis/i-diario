class DisciplineDecorator
  # Discipline#to_s devolve o nome da área para toda disciplina de área que agrupa descritores; a
  # agrupadora já tem o nome da área como descrição. A disciplina do registro em edição entra na
  # lista quando não está nela, para o campo não ficar sem rótulo.
  def self.data_for_select2(disciplines, record_discipline = nil)
    disciplines = disciplines.to_a
    disciplines += [record_discipline] if record_discipline && disciplines.exclude?(record_discipline)

    disciplines.map do |discipline|
      OpenStruct.new(id: discipline.id, name: discipline.description, text: discipline.description)
    end
  end
end
