# Roteiro E2E: Habilidades do PEI entre o planejamento (etapa 4) e a avaliação (etapa 5)

## Contexto

Na etapa 4 do PEI (Planejamento Curricular), "Habilidades a desenvolver" é uma lista: cada habilidade é um item, adicionado pelo campo abaixo da lista ao pressionar Enter, com lixeira para remover e lápis para editar (o texto volta ao campo, e o Enter o grava no mesmo item), como nas listas de conteúdos.
Texto repetido (ignorando maiúsculas, acentos e espaços) é recusado na inclusão e na edição: fica no campo com o aviso "Esta habilidade já está na lista.".
Na etapa 5 (Avaliação Periódica), a disciplina ou campo de experiência planejado na mesma revisão aparece automaticamente, e cada habilidade planejada vira uma linha da tabela de habilidades, pendente de classificação, com as situações Adquirida, Em processo e Não adquirida.
O professor pode incluir habilidades extras e editar o texto de uma habilidade na etapa 5 sem alterar a etapa 4.
Objetivos da etapa e Metodologias e materiais da etapa 4 aparecem na etapa 5 só para leitura, no bloco "Planejamento curricular desta revisão (etapa 4)", cada um numa linha recolhível: fechada por padrão com a seta para a direita, aberta com a seta para baixo.

A linha espelhada da etapa 4 não tem lixeira na etapa 5.
Toda habilidade da etapa 5 tem lixeira: na habilidade ainda planejada na etapa 4 ela dispensa a habilidade desta avaliação (a linha some e não volta, e a etapa 4 não muda); na extra e na que saiu da etapa 4 (sinalizada "Não consta mais no planejamento") ela apaga de fato.
Habilidade incluída na etapa 4 depois da avaliação aparece pendente na etapa 5, inclusive na visualização, na versão publicada e no PDF.
O que já foi classificado nunca é sobrescrito.

## Pré-requisitos

Os mesmos do roteiro do rascunho (`pei-rascunho-roteiro.md`): usuário administrador ou servidor com turma no perfil, aluno cursando sem PEI no ano letivo, hoje dia letivo da turma e ao menos uma disciplina vinculada à turma.
O fluxo cria um PEI pela tela e o exclui no último cenário.

## Cenários

### Happy Path

#### CT-01: Habilidades adicionadas na etapa 4 aparecem pendentes na etapa 5, na disciplina espelhada
- **Dado que** o usuário criou um PEI com uma data de revisão e, na etapa 4, adicionou uma disciplina com duas habilidades
- **Quando** clica em Próxima
- **Então** a etapa 5 mostra a mesma disciplina sem precisar adicioná-la, sem lixeira na linha, com as duas habilidades pendentes de classificação e, no bloco "Planejamento curricular desta revisão (etapa 4)", a linha "Objetivos da etapa" que abre pela seta e mostra o texto informado

**Detalhes Técnicos:**
- Lista da etapa 4: `#pei-step-4 .iep-skill-list`, campo `.iep-skill-add` (Enter adiciona), itens `li.iep-skill-item`
- Etapa 5: `#pei-step-5 .iep-component-panel` sem `legend .remove_fields`; tabela `.iep-skill-table tr.iep-skill-item` com `.iep-skill-badge-pending`
- Referência: `.iep-planning-reference`, linhas `.iep-planning-field` com `.iep-planning-field-toggle` (seta) e `.iep-planning-field-body` (collapse)
- Wait: resposta do `POST`/`PATCH` com `draft=1`

#### CT-02: Habilidade repetida é recusada com aviso, ignorando maiúsculas e acentos, também na edição
- **Dado que** a lista da etapa 4 tem as habilidades "um", "dois" e "três"
- **Quando** o usuário tenta adicionar "HABILIDADE E2E UM" e "Habilidade E2E tres", e na edição de "dois" tenta gravar "habilidade e2e um"
- **Então** nenhuma entra: o texto fica no campo com o aviso "Esta habilidade já está na lista.", que some ao voltar a digitar; a edição continua aberta até um texto válido, e a lista fica como estava

**Detalhes Técnicos:**
- Aviso: `.iep-skill-add-warning` abaixo do campo `.iep-skill-add`; item em edição fica com a classe `iep-skill-editing` (oculto)
- A mesma régua vale no servidor: a validação do model recusa a repetida com "já está na lista"

#### CT-03: A visualização mostra as habilidades planejadas pendentes na etapa 5 antes de qualquer avaliação
- **Dado que** a etapa 4 foi salva com habilidades e a etapa 5 nunca foi tocada
- **Quando** o usuário abre a visualização do PEI e vai à etapa 5
- **Então** a tabela mostra as habilidades planejadas pendentes de classificação, sem campo de adição

**Detalhes Técnicos:**
- Visualização: mesma URL do PEI sem o sufixo de edição; tabela `.iep-skill-table tr.iep-skill-item` com `.iep-skill-badge-pending`, sem `.iep-skill-add`
- A versão publicada e o PDF seguem a mesma regra pelo snapshot (habilidade planejada sem avaliação entra como pendente)

#### CT-04: Classificar, editar e incluir habilidade extra na etapa 5 é salvo na troca de etapa
- **Dado que** a etapa 5 mostra as habilidades pendentes
- **Quando** o usuário marca uma como Adquirida, edita o texto de outra pelo lápis, adiciona uma habilidade extra e troca de etapa
- **Então** ao recarregar a página a etapa 5 mantém a classificação, o texto editado e a extra (com lixeira), e a etapa 4 continua com os textos originais

**Detalhes Técnicos:**
- Rádios: `input[type=radio][name$="[status]"]`; lápis `.iep-skill-edit` devolve o texto ao campo `.iep-skill-add` e esconde a linha; Enter grava no mesmo item e o mostra de novo
- A extra tem `.remove_fields`; a espelhada não

#### CT-05: Excluir na etapa 5 uma habilidade ainda planejada a dispensa
- **Dado que** a etapa 5 mostra uma habilidade pendente que continua na etapa 4
- **Quando** o usuário clica na lixeira dela e troca de etapa
- **Então** a habilidade continua na lista da etapa 4 e, ao recarregar, não aparece mais na etapa 5

**Detalhes Técnicos:**
- Lixeira que dispensa: `.iep-skill-dismiss` (grava o hidden `.iep-skill-dismissed` = 1 e esconde a linha); a que apaga de fato é o `.remove_fields` do cocoon

#### CT-06: Remover as habilidades na etapa 4 sinaliza as já avaliadas na etapa 5, com lixeira
- **Dado que** uma habilidade foi classificada e outra teve o texto editado na etapa 5
- **Quando** o usuário remove as duas na etapa 4 e troca de etapa
- **Então** na etapa 5 as duas continuam, sinalizadas "Não consta mais no planejamento" e com lixeira, com a classificação mantida; a habilidade pendente nunca tocada sumiria

**Detalhes Técnicos:**
- Sinalização: `.iep-skill-badge-unlinked`

#### CT-07: Excluir o PEI pela listagem
- Limpeza do fluxo: arquiva o plano criado, como no roteiro do rascunho.
