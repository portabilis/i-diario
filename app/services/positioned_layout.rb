# Layout posicionado: as peças que montam um relatório convertido do Prawn já paginado, com cada
# elemento numa posição em pontos a partir do canto da folha, para a view só desenhar.
#
# Cada peça reproduz uma regra do Prawn (quebra de linha, larguras de coluna do prawn-table, altura e
# linha de base do texto na célula, encaixe do brasão), porque o relatório convertido precisa sair
# igual ao PDF antigo: com textos longos, a menor diferença de quebra muda a paginação inteira. Uma
# conta ajustada pelo comportamento do CSS deixa de bater com o relatório impresso.
#
# Relatório novo não usa estas peças: ele nasce no layout report_pluto e deixa o motor quebrar o texto.
module PositionedLayout
end
