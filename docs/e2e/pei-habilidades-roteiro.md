# Roteiro E2E: Habilidades do PEI entre o planejamento (etapa 4) e a avaliação (etapa 5)

## Contexto

Na etapa 4 do PEI (Planejamento Curricular), "Habilidades a desenvolver" é uma lista: cada habilidade é um item, adicionado pelo campo abaixo da lista ao pressionar Enter, com lápis para editar e lixeira para remover.
Na etapa 5 (Avaliação Periódica), a disciplina ou campo de experiência planejado na mesma revisão aparece automaticamente, e cada habilidade planejada vira uma linha da tabela de habilidades, pendente de classificação, com as situações Adquirida, Em processo e Não adquirida.
O professor pode incluir habilidades extras e editar o texto de uma habilidade na etapa 5 sem alterar a etapa 4.
Objetivos da etapa e Metodologias e materiais da etapa 4 aparecem na etapa 5 só para leitura, no bloco "Planejamento desta revisão".

A linha espelhada da etapa 4 não tem lixeira na etapa 5, e a habilidade espelhada só ganha lixeira quando sai da etapa 4: aí ela fica sinalizada como "Não consta mais no planejamento".
Habilidade incluída na etapa 4 depois da avaliação aparece pendente na etapa 5.
O que já foi classificado nunca é sobrescrito.

## Pré-requisitos

Os mesmos do roteiro do rascunho (`pei-rascunho-roteiro.md`): usuário administrador ou servidor com turma no perfil, aluno cursando sem PEI no ano letivo, hoje dia letivo da turma e ao menos uma disciplina vinculada à turma.
O fluxo cria um PEI pela tela e o exclui no último cenário.

## Cenários

### Happy Path

#### CT-01: Habilidades adicionadas na etapa 4 aparecem pendentes na etapa 5, na disciplina espelhada
- **Dado que** o usuário criou um PEI com uma data de revisão e, na etapa 4, adicionou uma disciplina com duas habilidades
- **Quando** clica em Próxima
- **Então** a etapa 5 mostra a mesma disciplina sem precisar adicioná-la, sem lixeira na linha, com as duas habilidades pendentes de classificação e o bloco "Planejamento desta revisão" com os objetivos informados

**Detalhes Técnicos:**
- Lista da etapa 4: `#pei-step-4 .iep-skill-list`, campo `.iep-skill-add` (Enter adiciona), itens `li.iep-skill-item`
- Etapa 5: `#pei-step-5 .iep-component-panel` sem `legend .remove_fields`; tabela `.iep-skill-table tr.iep-skill-item` com `.iep-skill-badge-pending`
- Referência: `.iep-planning-reference`
- Wait: resposta do `POST`/`PATCH` com `draft=1`

#### CT-02: Classificar, editar e incluir habilidade extra na etapa 5 é salvo na troca de etapa
- **Dado que** a etapa 5 mostra as habilidades pendentes
- **Quando** o usuário marca uma como Adquirida, edita o texto de outra pelo lápis, adiciona uma habilidade extra e troca de etapa
- **Então** ao recarregar a página a etapa 5 mantém a classificação, o texto editado e a extra (com lixeira), e a etapa 4 continua com os textos originais

**Detalhes Técnicos:**
- Rádios: `input[type=radio][name$="[status]"]`; lápis `.iep-skill-edit`; campo `.iep-skill-input`
- A extra tem `.remove_fields`; a espelhada não

#### CT-03: Remover as habilidades na etapa 4 sinaliza as já avaliadas na etapa 5, com lixeira
- **Dado que** uma habilidade foi classificada e outra teve o texto editado na etapa 5
- **Quando** o usuário remove as duas na etapa 4 e troca de etapa
- **Então** na etapa 5 as duas continuam, sinalizadas "Não consta mais no planejamento" e com lixeira, com a classificação mantida; a habilidade pendente nunca tocada sumiria

**Detalhes Técnicos:**
- Sinalização: `.iep-skill-badge-unlinked`

#### CT-04: Excluir o PEI pela listagem
- Limpeza do fluxo: arquiva o plano criado, como no roteiro do rascunho.
