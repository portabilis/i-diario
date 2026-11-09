# Roteiro E2E: lançamento de avaliações conceituais em lote com etapa que não é da turma

## Contexto

O formulário de novo lançamento em lote (`/diario-de-avaliacoes-conceituais-em-lote/novo`) envia `POST` para
`/diario-de-avaliacoes-conceituais-em-lote`, e a resposta é uma tela de edição em lote com os alunos da turma
(`create`, `app/controllers/conceptual_exams_in_batchs_controller.rb:62-113`).

Antes da action, o `before_action` `set_classroom_and_step` monta a turma e a etapa enviadas
(`app/controllers/conceptual_exams_in_batchs_controller.rb:368-381`).
A etapa vem de `StepsFetcher#step_by_id`, que devolve `nil` quando a turma não tem calendário escolar ou quando o
id enviado não está entre as etapas do calendário da turma (`app/services/steps_fetcher.rb:33-37`).

O contrato é: sem etapa válida, o envio responde o formulário de novo, com a mensagem
`Selecione uma etapa do calendário letivo da turma informada.`, a turma que foi enviada no campo Turma e o resto
do formulário como o professor deixou.
Com o defeito, o `create` desreferencia `@step.id` (`app/controllers/conceptual_exams_in_batchs_controller.rb:63`) e
a resposta é a página de exceção.

O mesmo retorno ao formulário vale para os outros dois campos obrigatórios da tela, que também chegam vazios pela
tela: sem turma, a mensagem é `Selecione a turma do lançamento.`; com a data vazia ou impossível, é
`deve ser um dia letivo da etapa informada`.

Este roteiro cobre o critério de aceite da issue: a etapa vazia e a etapa que não pertence à turma voltam ao
formulário com aviso, em vez de derrubar a tela.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração.
- Sessão do professor em `spec/e2e/.auth/teacher.json`, gravada pelo projeto `setup` do Playwright com
  `E2E_TEACHER_EMAIL` definida (não recriar o login).
- O professor é semeado pelo `rake e2e:seed`: o perfil dele tem turma, disciplina e professor correntes, senão os
  `before_action` de `require_current_classroom` e `require_current_teacher` redirecionam para a tela inicial.
- O vínculo do professor com a turma tem `allow_absence_by_discipline` maior que zero, que o seed grava nos dois
  vínculos da turma; sem ele `require_specific_teacher` devolve para a tela inicial com o aviso "Este recurso foi
  desenvolvido apenas para professores de áreas especificas"
  (`app/controllers/conceptual_exams_in_batchs_controller.rb:343-352`).
- A disciplina do perfil tem avaliação conceitual no exame da turma, que o seed garante ao escolher uma turma com
  `exam_rules.score_type` conceitual; senão `new` (`app/controllers/conceptual_exams_in_batchs_controller.rb:43-60`)
  redireciona para a lista de avaliações conceituais com "A disciplina selecionada não possui nota conceitual".

## Cenários

### Caminho do defeito

#### CT-06: enviar o formulário com a etapa vazia volta ao formulário com a mensagem

- **Dado que** o professor abriu o novo lançamento em lote, que nasce com a turma do perfil e a etapa vazia
- **Quando** envia o formulário sem etapa escolhida, que é o estado em que o formulário fica depois de trocar a
  turma
- **Então** a tela volta ao formulário com a mensagem `Selecione uma etapa do calendário letivo da turma informada.`
  e o formulário continua visível, sem página de exceção e sem criar lançamento

Oráculo: a resposta do `POST` (200 com o formulário e o aviso com o defeito consertado, 500 com o defeito) e o que
o navegador renderiza: a mensagem em `#flash-messages` e o formulário visível.
A página de exceção não tem `#flash-messages` nem `form#new_conceptual_exam`, então a comparação distingue
o comportamento consertado do defeituoso.

**Detalhes Técnicos:**

- URL do formulário: `/diario-de-avaliacoes-conceituais-em-lote/novo`
- Envio: `POST /diario-de-avaliacoes-conceituais-em-lote`, campo de etapa em `#conceptual_exam_step_id`
- Botão: `#btn-save` ("Criar")
- Formulário renderizado na resposta: `form#new_conceptual_exam`, na própria URL da coleção
- Mensagem: `#flash-messages` com o texto `Selecione uma etapa do calendário letivo da turma informada.`
  (`config/locales/views/conceptual_exams_in_batchs.yml`, chave `conceptual_exams_in_batchs.messages.step_not_found`)
- A turma do perfil e a data do formulário continuam preenchidas na resposta
- O campo Etapa é um select2 sobre um input hidden (`app/inputs/select2_input.rb`), então o `required: true` de
  `_form.html.erb:23-24` não é aplicado pelo navegador: o envio vazio é caminho de tela, não parâmetro adulterado
- Trocar a turma limpa a etapa e recarrega a lista de etapas da turma escolhida
  (`app/assets/javascripts/views/conceptual_exams_in_batchs/new.js:5-10`), que é como o formulário chega ao envio
  vazio
- Asserção: status da resposta menor que 400, caminho final `/diario-de-avaliacoes-conceituais-em-lote`,
  `#flash-messages` contendo a mensagem e `form#new_conceptual_exam` visível

#### CT-07: enviar o formulário com a etapa de outro calendário volta ao formulário com a mensagem

- **Dado que** o professor abriu o novo lançamento em lote
- **Quando** envia o formulário com uma etapa que não está entre as etapas do calendário da turma, como o select
  desatualizado envia
- **Então** a mesma mensagem aparece no formulário, e a tela não cai

Oráculo: o mesmo do CT-06, com a etapa preenchida por um id que `StepsFetcher#step_by_id` não encontra.
A etapa de outra turma chega ao mesmo `nil`,
`app/services/steps_fetcher.rb:33-37`, e é o caso que o spec de controller cobre com uma etapa real de outro
calendário (`spec/controllers/conceptual_exams_in_batchs_controller_spec.rb`).

**Detalhes Técnicos:**

- O input hidden é preenchido pelo próprio jQuery da página com um id que nenhum calendário tem, como um select
  desatualizado enviaria
- Os mesmos seletores, URL, espera e asserções do CT-06

### Não regressão

Não há: a guarda só age no caso em que a etapa não existe para a turma, e o envio com etapa válida não passa por ela.
O caminho com etapa válida tem cobertura no CT-03 do roteiro do alcance da turma
(`docs/e2e/lancamento-conceitual-em-lote-alcance-da-turma-roteiro.md`).

## Navegação desta fase

Conferido na tela com a sessão do professor semeado, na turma "3° Ano 1 - M" (2026):

- `/diario-de-avaliacoes-conceituais-em-lote/novo` abre o formulário, com a turma do perfil já escolhida, a etapa
  vazia e a data de hoje;
- o "Criar" com a etapa vazia responde na URL da coleção, com o `form#new_conceptual_exam` visível, a turma e a data
  mantidas e o aviso `Selecione uma etapa do calendário letivo da turma informada.` em `#flash-messages`.

## Autovalidação do roteiro

- Critérios do pedido: 2 de 2 cobertos por cenário.
  1. "a etapa enviada não pertence ao calendário da turma" rastreia em CT-07, com um id que o calendário da turma
     não tem.
  2. "a turma está sem calendário escolar", e a etapa vazia que o formulário envia, rastreiam em CT-06: os três
     casos chegam ao mesmo `nil` de `StepsFetcher#step_by_id`.
- Cenários com rastreio: 2 de 2.
- Cenários navegados: 2 de 2.
- Divergências contra o critério de aceite: nenhuma.

| Achado | Decisão | Evidência |
|---|---|---|
| A tela só abre com o vínculo que permite lançar faltas por componente, e a base de demonstração não tem nenhum | O pré-requisito fica no roteiro e o seed do professor grava o vínculo com `allow_absence_by_discipline = 1` | `app/controllers/conceptual_exams_in_batchs_controller.rb:343-352` e `app/services/e2e_teacher_seeder.rb` |
| A etapa vazia e a etapa de outro calendário chegam ao mesmo `nil` | CT-06 e CT-07 exercitam os dois caminhos de tela, e o caso de outra turma com etapa real fica no spec de controller | `app/services/steps_fetcher.rb:33-37` |
| O `PUT create_or_update_multiple` tem a mesma guarda, porque compartilha o `before_action` | Sem CT próprio: a guarda é uma só para as duas actions, e o `PUT` da tela de edição em lote é o CT-03 do roteiro do alcance da turma | `app/controllers/conceptual_exams_in_batchs_controller.rb:10` e `368-381` |
| Turma vazia e data vazia ou impossível chegam ao mesmo retorno ao formulário | Ficam no spec de controller, com o aviso de cada campo: o mesmo envio as alcança pela tela, e uma sessão de E2E a mais só repetiria a espera | `spec/controllers/conceptual_exams_in_batchs_controller_spec.rb` e `app/controllers/conceptual_exams_in_batchs_controller.rb:368-395` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Turma sem calendário escolar | Exige uma turma do perfil sem `school_calendar` para o ano, dado que a base de demonstração não tem, e o resultado é o mesmo `nil` do CT-06 |
| Envio com a turma vazia e com a data vazia ou impossível | O aviso de cada campo fica no spec de controller: o mesmo retorno ao formulário os alcança, e a tela não oferece o envio sem turma |
