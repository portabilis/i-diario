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
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- O perfil precisa ter turma, disciplina e professor correntes, senão os `before_action` de
  `require_current_classroom` e `require_current_teacher` redirecionam para a tela inicial.
- O vínculo do professor com a turma precisa permitir lançar faltas por componente
  (`teacher_discipline_classrooms.allow_absence_by_discipline` diferente de zero), senão `require_specific_teacher`
  devolve para a tela inicial com o aviso "Este recurso foi desenvolvido apenas para professores de áreas
  especificas" (`app/controllers/conceptual_exams_in_batchs_controller.rb:343-352`).
- A disciplina do perfil precisa ter avaliação conceitual no exame da turma, senão `new`
  (`app/controllers/conceptual_exams_in_batchs_controller.rb:43-60`) redireciona para a lista de avaliações
  conceituais com "A disciplina selecionada não possui nota conceitual".

## Cenários

### Caminho do defeito

#### CT-06: enviar o formulário com a etapa vazia volta ao formulário com a mensagem

- **Dado que** o professor abriu o novo lançamento em lote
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
- Formulário renderizado na resposta: `form#new_conceptual_exam`
- Mensagem: `#flash-messages` com o texto `Selecione uma etapa do calendário letivo da turma informada.`
  (`config/locales/views/conceptual_exams_in_batchs.yml`, chave `conceptual_exams_in_batchs.messages.step_not_found`)
- O campo Etapa é um select2 sobre um input hidden (`app/inputs/select2_input.rb`), então o `required: true` de
  `_form.html.erb:23-24` não é aplicado pelo navegador: o envio vazio é caminho de tela, não parâmetro adulterado
- Trocar a turma limpa a etapa e recarrega a lista de etapas da turma escolhida
  (`app/assets/javascripts/views/conceptual_exams_in_batchs/new.js:5-10`), que é como o formulário chega ao envio
  vazio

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
- Os mesmos seletores, URL e espera do CT-06

### Não regressão

Não há: a guarda só age no caso em que a etapa não existe para a turma, e o envio com etapa válida não passa por ela.
O caminho com etapa válida não tem spec próprio hoje, e fica fora deste roteiro pela restrição de dado abaixo.

## Restrições de dado

A tela do lançamento em lote não abre no app deste run, e nenhum dos dois cenários se reproduz sem ela:

- `require_specific_teacher` devolve para a raiz porque a base de demonstração não tem nenhum vínculo de
  `teacher_discipline_classrooms` com `allow_absence_by_discipline` diferente de zero;
- o `new` recusa a disciplina sem avaliação conceitual, e a turma do perfil tem exame com regra de nota numérica
  (`exam_rules.score_type` com `ScoreTypes::NUMERIC` no lugar de `ScoreTypes::CONCEPT`).

A navegação para `/diario-de-avaliacoes-conceituais-em-lote/novo` com a sessão do E2E responde com `302` para `/`,
e a raiz mostra o aviso de professor de áreas específicas.
Sem a tela não há como enviar o formulário, então o par antes x depois também não se reproduz.

Os cenários estão escritos em `spec/e2e/diario-de-avaliacoes-conceituais-em-lote-etapa-fora-da-turma.spec.js` e
ficam em `test.skip` enquanto as duas condições de dado não valerem, com o aviso que a raiz mostrou no motivo do
pulo.
Quando a base de demonstração tiver um vínculo de professor com a turma que permita lançar faltas por componente e
uma turma com avaliação conceitual, os dois cenários voltam a rodar sozinhos.

## Autovalidação do roteiro

- Critérios do pedido: 2 de 2 cobertos por cenário.
  1. "a etapa enviada não pertence ao calendário da turma" rastreia em CT-07, com um id que o calendário da turma
     não tem.
  2. "a turma está sem calendário escolar", e a etapa vazia que o formulário envia, rastreiam em CT-06: os três
     casos chegam ao mesmo `nil` de `StepsFetcher#step_by_id`.
- Cenários com rastreio: 2 de 2.
- Cenários navegados: 0 de 2, pela restrição de dado descrita acima.
- Divergências contra o critério de aceite: não observáveis enquanto a tela não abrir para o perfil do E2E, e a
  guarda cobre os três casos num ponto só (`app/controllers/conceptual_exams_in_batchs_controller.rb:368-381`).

| Achado | Decisão | Evidência |
|---|---|---|
| A tela redireciona para `/` antes de renderizar, com o aviso de professor de área específica | CT-06 e CT-07 ficam em `test.skip` enquanto o vínculo do perfil tiver `allow_absence_by_discipline` zero | `app/controllers/conceptual_exams_in_batchs_controller.rb:343-352` e a navegação para `/diario-de-avaliacoes-conceituais-em-lote/novo` respondendo `302` para `/` |
| Mesmo passando o vínculo, a turma do perfil usa regra de nota numérica e o `new` devolveria para a lista de avaliações conceituais | O pré-requisito entra no roteiro, e o motivo do pulo é o aviso que a raiz mostrou | `app/controllers/conceptual_exams_in_batchs_controller.rb:43-60` e `exam_rules.score_type` da turma do perfil |
| A etapa vazia e a etapa de outro calendário chegam ao mesmo `nil` | CT-06 e CT-07 exercitam os dois caminhos de tela, e o caso de outra turma com etapa real fica no spec de controller | `app/services/steps_fetcher.rb:33-37` |
| O `PUT create_or_update_multiple` tem a mesma guarda, porque compartilha o `before_action` | Sem CT próprio: a tela que envia o `PUT` é a edição em lote, que só abre a partir da listagem, e a mesma restrição de dado a bloqueia; a guarda é uma só para as duas actions | `app/controllers/conceptual_exams_in_batchs_controller.rb:10` e `368-381` |
| Turma vazia e data vazia ou impossível chegam ao mesmo retorno ao formulário | Ficam no spec de controller, com o aviso de cada campo: o mesmo envio as alcança pela tela, e uma sessão de E2E a mais só repetiria a espera | `spec/controllers/conceptual_exams_in_batchs_controller_spec.rb` e `app/controllers/conceptual_exams_in_batchs_controller.rb:368-395` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Turma sem calendário escolar | Exige uma turma do perfil sem `school_calendar` para o ano, dado que a base de demonstração não tem, e o resultado é o mesmo `nil` do CT-06 |
| `PUT create_or_update_multiple` com a etapa inválida | A tela de edição em lote só abre pela listagem, bloqueada pela mesma restrição de dado; a guarda é a mesma e o spec de controller cobre as duas actions |
| Envio com etapa válida | Não muda com a guarda, e o caminho feliz não tem hoje spec de controller nem de tela: cobri-lo pede o mesmo dado que a base de demonstração não tem |
