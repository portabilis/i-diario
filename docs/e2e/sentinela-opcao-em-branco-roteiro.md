# Roteiro E2E: contrato do id da opção em branco do select2

## Contexto

Todo select2 do i-Diário recebe, como primeira opção, uma linha em branco cujo id é o sentinela
`empty` (`Select2Input::EMPTY_ELEMENT_ID`, `app/inputs/select2_input.rb`).
Escolher essa linha equivale a "sem filtro": o filtro genérico das listagens
(`ApplicationController.apply_filter_scopes`), o `Filterable` e o `LessonsBoardsFilterResolver`
descartam esse valor.

O sentinela nasce no back, repetido em cada ponto que monta a opção em branco: no initializer das
enumerações (`config/initializers/enumerate_it.rb`), nos decorators
(`conceptual_exam_value`, `infrequency_tracking`, `rounded_avaliations`, `school_calendar`, `user`,
`weekdays`), nos models `SchoolTermType`/`SchoolTermTypeStep`, no `LessonBoardsService` e na view
`app/views/learning_objectives_and_skills/import.html.erb`.
A constante dá fonte única a esses pontos; o risco que sobra é a divergência: se um ponto passar a
usar outro id, o filtro deixa de reconhecer a opção e a listagem volta a zerar.

Este roteiro verifica o contrato **na tela**: o id que o servidor renderiza no `data-elements` de
cada select2 é o mesmo id que o filtro genérico ignora na listagem que recebe aquela tela.
A substituição do literal pela constante não muda o valor (`empty` continua `empty`), então este
não é um roteiro de "antes quebrado, depois corrigido": é a guarda do contrato entre as duas pontas,
montada para acusar quando uma delas divergir.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL` (`http://demo.localhost:<porta>`)
- Sessão autenticada de `spec/e2e/.auth/user.json`, de um usuário com perfil de administrador
- Base demo com registros nas quatro listagens (a asserção de total sem filtro exige total maior que zero)

## Cenários

Os `CT` são numerados por arquivo, como nos demais specs de `spec/e2e/`: o
`learning_objectives_and_skills_empty_filter.spec.js` cobre o efeito do sentinela na listagem, e
este arquivo cobre o id renderizado e a amarração com o filtro.

### CT-01: a tela de importação renderiza a opção em branco com o sentinela

- **Dado que** o usuário abre `/objetivos-de-aprendizagem-e-habilidades/importar`
- **Quando** lê o `data-elements` do select2 de Etapa e do select2 de Modo de importação
- **Então** a primeira opção dos dois tem id `empty`

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades/importar`
- Seletores: `#import-step-select` (elementos de `BnccSteps.to_select`, ou seja, do initializer)
  e `#import-mode-select` (elementos montados na própria view `import.html.erb`, alterada por este card)
- Oráculo: o `data-elements` renderizado pelo servidor - o id da primeira opção é o sentinela
- Discrimina a divergência de um ponto de inserção: com o id do select2 de Modo trocado, só este CT
  fica vermelho (o de Etapa continua verde), como na prova de vermelho registrada abaixo

### CT-02: o filtro genérico descarta o id que a listagem renderiza

- **Dado que** o usuário abre `/objetivos-de-aprendizagem-e-habilidades` e mede o total sem filtro
- **Quando** lê o id da opção em branco do select2 de Etapa na própria página e acessa a mesma
  listagem com esse id em `filter[by_step]`
- **Então** a listagem continua com o mesmo total e sem "Nenhum registro encontrado"

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter[by_step]=<id lido da página>`
- Oráculo: `#page_entries_info` comparado ao total medido sem filtro, e ausência de `.no_record_found`
- A diferença em relação ao spec existente: aqui o id vem do `data-elements` renderizado, não do
  literal escrito no spec; é o que amarra a opção que a tela mostra ao valor que o filtro ignora

### CT-03: um valor diferente do sentinela continua filtrando (não regressão)

- **Dado que** o usuário mede o total da listagem sem filtro
- **Quando** acessa `/objetivos-de-aprendizagem-e-habilidades?filter[by_step]=child_school`
- **Então** o total cai, é maior que zero, e todas as linhas visíveis são da etapa "Educação infantil"

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter[by_step]=child_school`
- Oráculo: `#page_entries_info` menor que o total sem filtro e a terceira coluna de `#resources-tbody tr`
- Prova que a comparação de total do CT-02 distingue filtro ignorado de filtro aplicado

### CT-04: os filtros de tipo e etapa do plano de ensino ignoram o sentinela

- **Dado que** o usuário abre `/planos-de-ensino-por-disciplina` e mede o total sem filtro
- **Quando** lê o id da opção em branco do select2 de Tipo de etapa (e do de Etapa) e acessa a
  listagem com esse id no `filter` correspondente
- **Então** o total é o mesmo de quando não há filtro

**Detalhes Técnicos:**
- URL: `/planos-de-ensino-por-disciplina?filter[by_school_term_type_id]=<id>` e
  `?filter[by_school_term_type_step_id]=<id>`
- Seletores: `#filter_by_school_term_type_id` (`SchoolTermType.to_select2`) e
  `#filter_by_school_term_type_step_id` (`SchoolTermTypeStep.to_select2`), os dois models alterados
- Oráculo: `#page_entries_info` igual ao total sem filtro e ausência de `.no_record_found`

### CT-05: o filtro de tipo de notificação ignora o sentinela

- **Dado que** o usuário abre `/acompanhamento-de-infrequencias` e mede o total sem filtro
- **Quando** lê o id da opção em branco do select2 de Tipo de notificação e acessa a listagem com
  esse id em `filter[by_notification_type]`
- **Então** o total é o mesmo de quando não há filtro

**Detalhes Técnicos:**
- URL: `/acompanhamento-de-infrequencias?filter[by_notification_type]=<id>`
- Seletor: `#filter_by_notification_type`, alimentado por `InfrequencyTrackingDecorator.data_for_select2`
  (um dos decorators alterados; o decorator só insere a opção quando há itens, por isso a listagem
  precisa ter registros)
- Oráculo: `#page_entries_info` igual ao total sem filtro e ausência de `.no_record_found`

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Os outros pontos de inserção (`conceptual_exam_value`, `rounded_avaliations`, `school_calendar`, `user`, `weekdays`, `LessonBoardsService`) | Não têm tela determinística na base demo que distinga sentinela de valor real, ou repetem a mesma asserção de id dos CT-01/CT-04/CT-05. O id sendo o mesmo valor, o custo do E2E por ponto não se paga; a suíte RSpec cobre a montagem de cada um quando tem spec |
| `Filterable` (`search[...]`) | Caminho já coberto por `empty_select2_filter.spec.js` e `spec/models/concerns/filterable_spec.rb`; este roteiro olha o `has_scope :filter` (CT-02, CT-04, CT-05) |
| `LessonsBoardsFilterResolver` | O sentinela já era descartado no resolver e o quadro de aulas não tem tela que o exponha nesta base |

## Prova de vermelho

O contrato foi exercitado contra uma divergência real de um ponto de inserção:

1. O id da opção em branco do select2 de Modo de importação (`import.html.erb`) foi trocado
   temporariamente por `empty-divergente`, mantendo a constante do filtro intacta.
2. `npx playwright test --project=chromium --grep "CT-01" spec/e2e/select2_empty_option_sentinel.spec.js`
   ficou **vermelho** no mode select e **verde** no de Etapa (`BnccSteps.to_select`), provando que o
   spec acusa a divergência de um ponto sem depender dos outros.
3. O arquivo foi restaurado; a mesma suíte voltou **verde** (7 testes passando).
Nenhum registro de banco é escrito pelo spec, então não há estado a devolver.

## Autovalidação do roteiro

Contadores: 5 cenários, todos rastreando ao critério do pedido (fonte única do sentinela e o filtro
que o descarta); 4 telas mapeadas (importação de objetivos, listagem de objetivos, planos de ensino
por disciplina, acompanhamento de infrequências) e 6 pontos de inserção exercitados (view de
importação, initializer das enumerações, `SchoolTermType`, `SchoolTermTypeStep`,
`InfrequencyTrackingDecorator` e o filtro genérico por trás de todos).

| Verificação | Resultado |
|---|---|
| Cobertura: cada critério do pedido tem `CT` | "A opção em branco tem fonte única" → CT-01, CT-02, CT-04, CT-05 leem o id renderizado pelos pontos alterados; "o filtro genérico a descarta" → CT-02, CT-04, CT-05; "o filtro vizinho continua valendo" e "um valor real continua filtrando" → CT-03 |
| Aderência: cada `CT` rastreia a um critério | CT-03 é a guarda de não regressão de CT-02 (prova que a comparação de total distingue os dois estados); os demais exercitam direto o id do sentinela |
| Navegabilidade: cada `CT` tem tela e passo inicial | As quatro URLs foram navegadas e confirmadas na Fase 3; todas partem de tela alcançável pelo menu lateral com a sessão do `.env.e2e` |

| Achado | Decisão | Evidência |
|---|---|---|
| A substituição do literal pela constante não muda o valor, então o spec não fica vermelho sem o conserto | O contrato é exercitado contra uma divergência de um ponto de inserção (um id trocado só no select2 de Modo), que é o risco descrito no pedido; a prova está em "Prova de vermelho" | Navegação: id de `#import-mode-select` trocado para `empty-divergente` → CT-01 vermelho no modo e verde na etapa |
| O `data-elements` é um atributo do back, não um texto da tela | É o oráculo mais forte para um id: é o servidor que decide o id da opção, e é ele que o filtro compara | `app/inputs/select2_input.rb`, `config/initializers/enumerate_it.rb`, `app/views/learning_objectives_and_skills/import.html.erb` |
| Os totais das listagens são dado da base, não do código | Nenhum `CT` crava número: cada um mede o total sem filtro na própria execução e compara com o total do sentinela | `#page_entries_info` em `abrirListagem` |
| O total da listagem de infrequências é pequeno (7 registros) | O `CT-05` exige total sem filtro maior que zero antes de comparar, para não passar sobre listagem vazia | Navegação: `Exibindo 7 à 7 de 7 no total` sem filtro |
