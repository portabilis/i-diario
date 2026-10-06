# Situação de uma habilidade na avaliação periódica (seção 5 do PEI). Sem valor = pendente de
# classificação: a habilidade veio do planejamento e o professor ainda não a avaliou.
class IepSkillStatuses < EnumerateIt::Base
  associate_values :acquired, :in_progress, :not_acquired
end
