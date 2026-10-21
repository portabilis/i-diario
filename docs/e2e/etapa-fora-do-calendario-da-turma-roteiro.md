# Roteiro E2E: etapa fora do calendário da turma

## Contexto

As etapas de um ano letivo vêm do calendário da turma quando ela tem um próprio, senão do calendário da escola (`StepsFetcher#school_calendar_steps`).
Por isso duas turmas podem ter etapas com ids diferentes, e `StepsFetcher#step_by_id` devolve nulo quando a etapa não pertence ao calendário da turma consultada.

O diário de recuperações de etapas e as notas de transferência usam as etapas da turma do registro.
O campo Etapa do formulário lista as etapas dessa turma, e a etapa que não pertence ao calendário dela vira aviso em vez de erro: erro de validação no formulário do diário e resposta 422 com a mensagem nos endpoints JSON.

Telas envolvidas:

- **Edição do diário de recuperações de etapas** (`/diario-de-recuperacoes-de-etapas/:id/editar`), view `app/views/school_term_recovery_diary_records/_form.html.erb`.
- **Edição da nota de transferência** (`/notas-de-transferencia/:id/editar`) e **nova nota de transferência** (`/notas-de-transferencia/novo`), view `app/views/transfer_notes/_form.html.erb` e JS `app/assets/javascripts/views/transfer_notes/form.js`.
- **Endpoints JSON** `alunos-do-diario-de-notas/old_notes`, `notas-de-transferencia/notas-atuais` e `alunos/em-recuperacao`.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run.
- Sessão autenticada em `spec/e2e/.auth/user.json`.
- O perfil do usuário do `.env.e2e` precisa ter turma, disciplina e etapa, além de um professor vinculado.
- A base demo precisa ter um registro de diário de recuperações de etapas e uma nota de transferência de turma diferente da turma do perfil.
  O roteiro usa o diário `1` e a nota `1` da base demo.
- Sem esses registros os cenários de tela reprovam (o registro deixa de existir), e não são pulados: a base é fixa e a ausência do dado esconde o defeito investigado.

## Cenários

### Tela do diário de recuperações de etapas

#### CT-01: Editar um diário de outra turma carrega a etapa da turma do registro
- **Dado que** o perfil do usuário está na turma A e o diário pertence à turma B, com calendários diferentes
- **Quando** o professor abre a edição do diário
- **Então** o campo Etapa lista as etapas do calendário da turma B, com a etapa do registro selecionada, e a lista de alunos é montada

**Detalhes Técnicos:**
- Caminho: `/diario-de-recuperacoes-de-etapas/1/editar`
- Oráculo: resposta 200 na navegação; o valor e a lista do campo `#school_term_recovery_diary_record_step_id` são as etapas da turma do registro, e não as do perfil, que saem de `/notas-de-transferencia/novo`; `#recovery-diary-record-students tr.nested-fields` visível
- O campo Etapa é um input do select2: as opções ficam em `data-elements`, no formato `{id, name, text}`
- Sem o conserto a navegação devolve 500 (a etapa da turma do perfil não existe no calendário da turma do registro e o cálculo da média estoura em `step.start_at`)

#### CT-02: Editar uma nota de transferência de outra turma carrega a etapa da turma do registro
- **Dado que** o perfil do usuário está na turma A e a nota pertence à turma B, com calendários diferentes
- **Quando** o professor abre a edição da nota
- **Então** o campo Etapa lista as etapas da turma B, com a etapa da nota selecionada

**Detalhes Técnicos:**
- Caminho: `/notas-de-transferencia/1/editar`
- Oráculo: resposta 200; o valor de `#transfer_note_step_id` está entre as opções do próprio campo e não está entre as etapas do perfil (lidas em `/notas-de-transferencia/novo`); a turma da nota difere da turma do perfil
- Sem o conserto o campo Etapa lista as etapas do perfil e a nota abre com uma etapa de outro calendário, que o JS envia para os endpoints de notas

### Endpoints JSON

#### CT-03: Os endpoints avisam quando a etapa não pertence ao calendário da turma, e pedem a etapa quando ela não vem
- **Dado que** a etapa enviada é de outro calendário para a turma do registro, ou nenhuma etapa foi enviada
- **Quando** a requisição chega a `old_notes`, `notas-atuais` e `em-recuperacao`
- **Então** a resposta é 422 com a mensagem `A etapa informada não pertence ao calendário da turma.`; sem etapa, a mensagem é `Informe a etapa.`; e com a etapa da própria turma os endpoints continuam respondendo 200

**Detalhes Técnicos:**
- Turma, disciplina e data saem da edição do diário (`#school_term_recovery_diary_record_...`); a etapa estrangeira é a primeira etapa do perfil, lida em `/notas-de-transferencia/novo`
- A requisição sai de dentro da página (`fetch`), com a sessão do usuário: o cliente HTTP do Node não resolve o host `*.localhost` do run
- Caminhos: `/alunos-do-diario-de-notas/old_notes.json`, `/notas-de-transferencia/notas-atuais.json`, `/alunos/em-recuperacao.json`
- A etapa vazia é o mesmo parâmetro com `step_id=` vazio: o pedido não tem como ser de outro calendário, e a resposta pede a etapa
- Controle positivo: `old_notes` responde 200 com a propriedade `old_notes` e `em-recuperacao` responde 200 com a propriedade `students` quando a etapa é da própria turma
- Sem o conserto os três endpoints devolvem 500 (`NoMethodError` em `start_at`)

#### CT-04: A tela de nova nota mostra a mensagem do servidor quando a etapa não é do calendário da turma
- **Dado que** o professor preencheu turma, disciplina, etapa, data e aluno na nova nota de transferência
- **Quando** a etapa enviada deixa de pertencer ao calendário da turma
- **Então** a tela exibe a mensagem do servidor, e não o texto genérico de falha

**Detalhes Técnicos:**
- Caminho: `/notas-de-transferencia/novo`
- A data digitada é a data inicial da primeira etapa do perfil, lida na descrição da própria etapa
- Etapa e aluno são escolhidos no select2 (`#s2id_..._step_id a.select2-choice` e `#s2id_..._student_id a.select2-choice`, com as opções em `#select2-drop .select2-results li`)
- Primeiro o fluxo completo com a etapa da turma, sem o aviso; depois a etapa é trocada por um id que não existe no calendário da turma, sem disparar o `change` do próprio campo, e a mudança do aluno é quem dispara as requisições, como o select desatualizado faria
- Oráculo: `#flash-messages` com `A etapa informada não pertence ao calendário da turma.`; sem o conserto do handler o mesmo fluxo mostra `Ocorreu um erro ao buscar as notas do aluno na turma anterior.`

### Formulário do diário de recuperações de etapas

#### CT-05: Salvar o diário com etapa de outro calendário mostra o aviso no campo, sem derrubar a tela
- **Dado que** o professor abriu a edição de um diário de outra turma e o formulário envia a etapa de outro calendário para a turma do registro
- **Quando** o professor clica em Salvar
- **Então** o formulário é renderizado de novo com o aviso `não pertence à turma selecionada` no campo Etapa e a lista de alunos continua visível

**Detalhes Técnicos:**
- Caminho: `/diario-de-recuperacoes-de-etapas/1/editar`; o Salvar envia `POST /diario-de-recuperacoes-de-etapas/1` com `_method=put`
- O campo Etapa é readonly na edição: a etapa de outro calendário entra no input hidden `#school_term_recovery_diary_record_step_id`, como um select desatualizado enviaria
- Etapa estrangeira: a primeira etapa do calendário do perfil, lida em `/notas-de-transferencia/novo`
- Oráculo: resposta 200 na submissão; o texto `não pertence à turma selecionada` visível; `#recovery-diary-record-students tr.nested-fields` visível
- O roteiro não lê o banco: que a validação do campo Etapa barra o save fica coberto em `spec/controllers/school_term_recovery_diary_records_controller_spec.rb`
- Sem o conserto a submissão responde 500 (`undefined method 'start_at' for nil:NilClass` na coluna "Média atual")

## Autovalidação do roteiro

Cobertura: os critérios do pedido têm `CT`.

| Critério | `CT` que exercita |
| --- | --- |
| A tela avisa que a etapa é inválida, em vez de erro 500 | CT-03 (endpoints), CT-04 (mensagem na tela), CT-05 (formulário do diário) |
| O diário de recuperação de etapas monta a lista de alunos com a etapa da turma do registro | CT-01 |
| A tela de notas de transferência usa as etapas da turma do registro | CT-02 |
| Os endpoints `old_notes`, `current_notes` e `in_recovery` não estouram com etapa de outro calendário | CT-03 |
| O endpoint pede a etapa quando ela não vem, em vez de culpar o calendário | CT-03 |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| A origem do defeito exige um registro de turma diferente da turma do perfil, e a lista da tela filtra pela turma do perfil | O roteiro abre a edição do registro pela URL, que é a rota que a tela expõe e o caminho que o defeito percorre | `TransferNotesController#index` filtra por `@classrooms`, que para o perfil admin é a turma corrente |
| A base demo não tem registro de recuperação de etapas nem de transferência de 2026, o ano do perfil | Os registros usados são os da base demo (`1` e `1`), de turmas de outros calendários | `select classroom_id, year from classrooms where id in (select classroom_id from recovery_diary_records)` na base demo |
| Uma etapa que não existe no calendário da turma não é um id de outro calendário, mas percorre a mesma resolução nula | O CT-04 usa um id fora do calendário para o cenário do select desatualizado; o CT-03 usa a etapa real de outro calendário | `StepsFetcher#step_by_id` devolve nulo para os dois casos |
| `current_notes` cria `DailyNote` quando a avaliação não tem diário | O controle positivo do CT-03 cobre só `old_notes` e `in_recovery`, que são leitura | `TransferNotesController#current_notes` (`DailyNote.find_or_create_by!`) |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Cálculo da média com a etapa da turma do registro | Coberto nos specs de unidade (`spec/services/students_in_recovery_fetcher_spec.rb` e `spec/services/student_recovery_average_calculator_spec.rb`); o CT-01 só prova que a lista é montada |
| Gravação do diário de recuperação com etapa válida | O roteiro não altera dado da base: o CT-05 exercita só o caminho em que a validação barra o save |
