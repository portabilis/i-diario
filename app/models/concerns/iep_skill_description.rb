# Comparação de descrições de habilidade do PEI "iguais para o professor": sem diferença de
# maiúsculas, acentos e espaços repetidos. A mesma régua do JS da lista (skill_lists.js), para
# a validação do servidor recusar o que a tela recusa.
module IepSkillDescription
  def self.normalize(text)
    I18n.transliterate(text.to_s).downcase.squish
  end

  def self.same?(first, second)
    normalize(first) == normalize(second)
  end
end
