## Roteiro E2E: impressão por etapa sem etapa no calendário

### Contexto

O menu Imprimir do diário de frequência e da chamada em lote monta o link "Por etapa" quando a tela é desenhada, e o período do link sai da etapa que cobre a data da chamada.
Quando nenhuma etapa do calendário cobre a data, a busca da etapa devolve nulo, e o helper da impressão chamava `start_at` nesse nulo: a tela respondia 500 e o professor ficava sem abrir, editar ou excluir a chamada.

Com o conserto a tela responde 200, o item "Por etapa" aparece desabilitado com o motivo escrito, e as demais opções de impressão continuam funcionando.

Telas envolvidas:

- **Diário de frequência** (`/diario-de-frequencia/edit_multiple`), view `app/views/daily_frequencies/edit_multiple.html.erb`.
- **Chamada em lote** (`/frequencia-em-lote/create_or_update_multiple`), view `app/views/daily_frequencies_in_batchs/create_or_update_multiple.html.erb`.

### Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run.
- Sessão autenticada em `spec/e2e/.auth/user.json`.
- A base demo precisa ter uma chamada gravada cuja data não caia em nenhuma etapa do calendário da turma.
  O roteiro usa a chamada de 07/02/2024 da Pré I (turma 62, unidade 3, disciplina 1, aulas 1 a 4): a etapa da turma foi redefinida depois do lançamento e a primeira etapa só começa em 10/02/2024.
- A mesma chamada tem as aulas 3 e 4 de 18/03/2024 dentro da primeira etapa, usada como controle positivo.
- A chamada em lote usa a turma do próprio perfil (6º Ano 1 - M, 2026) numa data com frequência gravada dentro da etapa: 17/08/2026, segunda-feira, disciplina 6, período 1.

### Cenários

#### CT-01: A chamada gravada fora de qualquer etapa abre a tela com o item Por etapa desabilitado

- **Dado que** a data da chamada não pertence a nenhuma etapa do calendário da turma
- **Quando** o professor abre o diário de frequência
- **Então** a tela responde 200, o menu Imprimir mostra o item "Por etapa" desabilitado com o motivo escrito, e o item "Por mês" continua um link para o relatório do mês

**Detalhes Técnicos:**

- Caminho: `/diario-de-frequencia/edit_multiple?daily_frequency[unity_id]=3&daily_frequency[classroom_id]=62&daily_frequency[frequency_date]=07/02/2024&daily_frequency[discipline_id]=1&daily_frequency[period]=1&class_numbers[]=1..4`
- Oráculo: resposta 200 na navegação; `li.disabled` do `.dropdown-menu` com o texto `Por etapa (a data não pertence a nenhuma etapa do calendário)` e sem `href`; o `href` de "Por mês" com `start_at]=01/02/2024` e `end_at]=29/02/2024`
- Sem o conserto a navegação devolve 500 (a página de exceção do Rails, sem menu Imprimir)

#### CT-02: Com a data dentro de uma etapa, o item Por etapa imprime o período da etapa

- **Dado que** a data da chamada pertence à primeira etapa do calendário da turma
- **Quando** o professor abre o diário de frequência e usa o menu Imprimir
- **Então** o link "Por etapa" leva o início e o fim dessa etapa, e não existe item desabilitado

**Detalhes Técnicos:**

- Caminho: mesma tela, com `daily_frequency[frequency_date]=18/03/2024`, `daily_frequency[period]=4` e `class_numbers[]=3..4`
- Oráculo: o `href` do link "Por etapa" com `start_at]=10/02/2024` e `end_at]=14/04/2024`; nenhum `li.disabled` no menu

#### CT-03: O menu Imprimir da chamada em lote imprime o período da etapa

- **Dado que** a chamada em lote tem frequência gravada numa data dentro de uma etapa
- **Quando** o professor abre a chamada em lote e usa o menu Imprimir
- **Então** o link "Por etapa" leva o início e o fim da etapa que cobre a data, e não existe item desabilitado

**Detalhes Técnicos:**

- Caminho: `/frequencia-em-lote/create_or_update_multiple?start_date=2026-08-17&end_date=2026-08-17&classroom_id=136&discipline_id=6&period=1`
- Oráculo: o `href` do link "Por etapa" com `start_at]=01/07/2026` e `end_at]=30/12/2026`; nenhum `li.disabled` no menu
- O menu Imprimir da chamada em lote só aparece quando todas as frequências do período já têm registro, e a tela monta os dias pelas aulas do professor do perfil: a data escolhida é uma segunda-feira com aula da disciplina do perfil

### Autovalidação do roteiro

| Critério | `CT` que exercita |
| --- | --- |
| Imprimir por etapa não devolve 500 quando não há etapa para a data | CT-01 |
| A tela informa que a data não pertence a nenhuma etapa do calendário | CT-01 |
| Com etapa, a impressão por etapa continua abrindo o período da etapa | CT-02, CT-03 |
| As demais opções de impressão continuam funcionando | CT-01 (Por mês) |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| A origem do defeito exige uma turma cuja chamada gravada esteja fora de todas as etapas, e o diário de frequência recusa turma diferente da do perfil | O arquivo troca o perfil no começo e devolve o que encontrou no fim, inclusive quando a asserção falha | `DailyFrequenciesController#require_valid_daily_frequency_classroom` redireciona quando a turma do pedido difere da turma do perfil |
| O perfil é coluna de users no banco, não de sessão | O spec se declara serial e pede rodada isolada (`npx playwright test spec/e2e/frequencia-impressao-por-etapa-sem-etapa.spec.js`): em paralelo, outro spec leria a turma trocada | `users.current_classroom_id` |
| A chamada em lote monta os dias pelas aulas do professor do perfil e só mostra o menu com todas as frequências gravadas | O CT-03 usa a turma do próprio perfil, numa data com aula e frequência gravada | `DailyFrequenciesInBatchsController#allocation_dates` e `#view_data` |

### Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Chamada em lote com a data fora de qualquer etapa | A base demo não tem turma com quadro de aulas e chamada gravada fora das etapas (auditoria abaixo); o ramo sem etapa dessa view está coberto por `spec/controllers/daily_frequencies_in_batchs_controller_spec.rb`, que renderiza a view com `render_views` |
| Relatório de frequência do período da etapa | O roteiro compara o link; a geração do relatório é do `ReportGenerator`, coberta pelos specs de relatório |

### Auditoria de dados do cenário fora de escopo

A tela da chamada em lote só mostra o menu Imprimir quando todas as frequências do período pedido já estão gravadas, e só monta os dias de uma turma que tenha quadro de aulas para o professor e a disciplina do perfil.
Para o cenário sem etapa existir no navegador, a turma precisa das duas coisas ao mesmo tempo: quadro de aulas e uma chamada gravada cuja data não caia em nenhuma etapa do calendário dela.

Na base de demonstração, as duas condições não se encontram:

- 26 turmas têm quadro de aulas, e nenhuma delas tem frequência gravada fora de todas as etapas do próprio calendário.
- Fora desse grupo, as únicas turmas com frequência gravada fora das etapas são a Pré I de 2024 (turma 62, o vão entre 17/06 e 18/08 do calendário da turma) e o 9º Ano 1 - M de 2024 (turma 66, calendário da unidade começando em 13/02), e nenhuma das duas tem quadro de aulas.

A conta sai do próprio banco do tenant: `lessons_boards` para as turmas com quadro, e `school_calendar_steps` / `school_calendar_classroom_steps` contra `daily_frequencies.frequency_date` para as datas sem etapa.
Criar o dado que falta seria fixture, e o roteiro usa o que a base tem.
