# Roteiro E2E: alcance da turma no lançamento de nota

## Contexto

As ações de nota e de frequência recebem a turma, o aluno e a avaliação pela requisição, e o
Pundit do projeto autoriza a feature da tela, não o registro: quem alcança a tela alcança
qualquer turma. O card fecha os dois lados do buraco.

Primeiro, cada ação passa a chamar a policy da tela e o alcance da turma
(`app/controllers/concerns/classroom_reach.rb`): administrador alcança tudo, servidor alcança as
turmas da unidade do papel e professor alcança as turmas de `teacher_discipline_classrooms`
ativos e não descartados. Quem está fora do alcance é redirecionado para a raiz. O professor vê o
flash "Você não tem mais vínculo com esta turma. Para corrigir algum lançamento, procure a
secretaria da escola." (`pundit.classroom_reach.teacher_without_link`), o mesmo para a turma
que nunca foi dele e para a do vínculo descartado; o servidor fora da unidade vê o flash padrão do
Pundit.

Segundo, a edição da nota deixa de aceitar `avaliation_id` no corpo do formulário
(`app/controllers/daily_notes_controller.rb`): a avaliação não é enviada pelo formulário de
edição, é só exibida, e aceitá-la move a nota - com as notas dos alunos - para a avaliação de
outra turma.

Terceiro, a leitura das notas antigas do aluno (`DailyNoteStudentsController#old_notes`) passa a
exigir que o aluno esteja enturmado na turma do pedido. A tela de nota de transferência pede as
notas de um aluno em outras turmas; sem essa conferência, o aluno de outra turma devolve as
notas dele para quem alcança a turma do pedido.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter turma, disciplina, avaliação e professor correntes: sem eles os
  `before_action` de `DailyNotesController` redirecionam para a tela inicial e o roteiro mede
  outra coisa
- A base de demonstração precisa de pelo menos dois diários na turma e disciplina correntes, com
  avaliações diferentes, e de um deles completo (com alunos e notas), que é o diário usado nos
  cenários de escrita

## Cenários

### Caminho do defeito

#### CT-01: a edição da nota ignora a avaliação enviada no formulário

- **Dado que** o professor abre a edição de um diário completo da turma corrente
- **Quando** envia o formulário com um `daily_note[avaliation_id]` de outra avaliação da mesma
  turma, que o formulário de edição não tem
- **Então** o diário continua na avaliação dele, com a mesma data de prova, e a tela de edição
  segue mostrando a avaliação original

Oráculo: o cabeçalho do diário na tela de edição depois do `POST` - Escola, Turma, Disciplina e
Avaliação renderizados a partir do registro gravado. Antes da correção o `POST` grava a avaliação
nova e o cabeçalho passa a mostrar a avaliação alheia; depois dela o cabeçalho continua igual.

**Detalhes Técnicos:**
- Diário: a linha de status "Completo" da lista, aberta pelo "Editar"
  (`/diario-de-avaliacoes/<id>/editar`)
- Avaliação alheia: o `#exemption_avaliation_id` da edição de outro diário da lista, que é a
  avaliação daquele diário
- Envio: `page.evaluate` que acrescenta um input escondido `daily_note[avaliation_id]` ao
  `form.smart-form` do diário e chama `submit()`, com `page.waitForNavigation()` na corrida
- Asserções: a quarta célula de `.widget-body > table tbody tr` contém a descrição da avaliação
  original e não contém a da outra avaliação

#### CT-02: as notas antigas de aluno de outra turma não são servidas

- **Dado que** o usuário pede as notas antigas de um aluno que não está enturmado na turma
- **Quando** a requisição chega em `/alunos-do-diario-de-notas/old_notes.json` com a turma, a
  disciplina e a etapa correntes
- **Então** a resposta é o redirecionamento para a tela inicial, e não as notas do aluno

Oráculo: o destino da resposta do endpoint. Antes da correção a resposta é `200` com o corpo
JSON das notas do aluno nas outras turmas; depois dela a resposta termina na raiz do app, que é
como o `rescue_from Pundit::NotAuthorizedError` responde.

**Detalhes Técnicos:**
- Endpoint: `/alunos-do-diario-de-notas/old_notes.json`, com `.json` porque a action responde só
  nesse formato (sem ele a resposta é a página de "Template is missing")
- Parâmetros: `classroom_id`, `student_id`, `discipline_id` e `step_id`
- Turma e disciplina: os inputs escondidos `#daily_note_classroom_id` e
  `#daily_note_discipline_id` de `/diario-de-avaliacoes/novo`
- Etapa: a primeira de `/daily_notes/fetch_steps.json?classroom_id=<turma>`, no formato
  `<id da etapa>:<id da turma>`
- Aluno de outra turma: `50`, aluno da base de demonstração enturmado em outra turma da mesma
  rede, sem enturmação na turma corrente (a enturmação é conferida contra a lista de alunos do
  diário antes da asserção)
- Requisição: `fetch` de dentro da página, que herda o cookie da sessão e segue o
  redirecionamento; a recusa é observada por `redirected` verdadeiro e pela URL final na raiz

### Não regressão

#### CT-03: o aluno da turma continua recebendo as notas antigas

- **Dado que** o usuário pede as notas antigas de um aluno do diário aberto, que está enturmado na
  turma
- **Quando** a requisição chega em `/alunos-do-diario-de-notas/old_notes.json` com a turma, a
  disciplina e a etapa correntes
- **Então** a resposta é `200` com o corpo JSON das notas antigas, sem redirecionamento

Oráculo: status `200`, `content-type` JSON e corpo com a chave `old_notes`, sem redirecionamento.
A conferência nova de
enturmação roda antes da consulta: se ela recusasse o aluno da própria turma, a tela de nota de
transferência pararia de carregar as notas antigas do caso legítimo, e a resposta seria o
redirecionamento.

**Detalhes Técnicos:**
- Aluno: o primeiro `input[name$="[student_id]"]` da lista de alunos da edição do diário
- Demais parâmetros e requisição: os mesmos do CT-02
- Asserções: `status() === 200` e `(await response.json()).old_notes` é uma lista

### Não verificável neste run

#### CT-04: o professor fora do alcance da turma é recusado na tela de nota e na frequência em lote

- **Dado que** um professor sem vínculo ativo com a turma abre a edição de um diário dela, ou
  envia o lançamento de frequência em lote dela
- **Quando** a requisição chega com a turma fora do alcance dele
- **Então** a resposta é o redirecionamento para a tela inicial com o flash "Você não tem mais
  vínculo com esta turma. Para corrigir algum lançamento, procure a secretaria da escola.", e
  nenhum registro é gravado

Não verificado: a recusa depende de um perfil que não alcança a turma, e a única sessão
disponível neste run é a do usuário administrador, que passa pela checagem antes de qualquer
consulta (o `authorize_classroom_reach` começa com `return if current_user.administrator?`).
Trocar o perfil pela tela é escrita na base de demonstração e não devolve a sessão do arquivo de
autenticação para o resto da suíte; a recusa fica coberta pelos specs de controller do card.

## Autovalidação do roteiro

- Critérios cobertos: 3 de 5. O card tem cinco ações citadas no pedido: `create/edit/update/
  destroy/history` da nota (CT-01 cobre a escrita que vem da requisição e é a única que a tela
  consegue distinguir com o perfil disponível), `old_notes` (CT-02 e CT-03) e
  `create_or_update_multiple` da frequência (CT-04, não verificável). `LearningObjectivesAndSkills
  #index` e `current_notes` não têm mudança visível com o perfil do run: nos dois a policy e o
  alcance passam para o administrador, e a ordem do `authorize` no `index` não muda o que a tela
  mostra para quem tem permissão nem para quem não tem.
- Cenários com rastreio: 4 de 4 (CT-01 e CT-02 rastreiam a recusa e a escrita que a requisição
  carrega; CT-03 rastreia a não regressão do caminho legítimo; CT-04 rastreia a recusa por
  alcance).
- Cenários não verificáveis: 1 (CT-04), declarado com o motivo.

| Achado | Decisão | Evidência |
|---|---|---|
| Nenhum perfil disponível alcança "fora do alcance da turma": o usuário do `.env.e2e` é administrador e o `authorize_classroom_reach` retorna antes de consultar | A recusa por turma sai da automação e fica coberta por spec de controller; o que a tela prova é a recusa por aluno fora da turma, que não depende do perfil | `app/controllers/concerns/classroom_reach.rb:11` e `users.admin = true` para o usuário 1 |
| O diário do topo da lista ("Prova Morro do Chapeu") não tem aluno nenhum, e salvar a edição dele estoura em `destroy_students_not_found` (`nil.any?`) | O CT-01 escolhe o diário de status "Completo", que tem alunos e notas, e pula quando a base não tem um | `daily_notes` sem `daily_note_students` para esse diário, e `app/controllers/daily_notes_controller.rb:310-314` |
| O endpoint `old_notes` responde só JSON, e o pedido sem `.json` devolve "Template is missing" | O CT-02 e o CT-03 pedem `.json`, que é o formato que a tela de nota de transferência usa | resposta `500` observada em `/alunos-do-diario-de-notas/old_notes?...` e `200` com `.json` |
| A página de edição tem dois `form.smart-form` (o diário e o modal de dispensa) | O CT-01 envia pelo primeiro, que é o do diário | `form[action="/diario-de-avaliacoes/<id>"]` e `form[action$="exempt_students"]` |
| O aluno de outra turma não sai da tela, e o id dele fica fixo no spec | A enturmação dele é conferida contra a lista de alunos do diário antes da asserção; se ele passar a ser da turma, o cenário é pulado em vez de medir outra coisa | lista de alunos do diário (`#students input[name$="[student_id]"]`) |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Recusa de turma de outra unidade para o servidor e de turma sem vínculo ativo para o professor | Depende de um perfil sem o alcance, que este run não tem; coberto por spec de controller |
| Frequência em lote em turma fora do alcance | Mesmo motivo, mais a escrita de frequência no banco de demonstração |
| `LearningObjectivesAndSkillsController#index` e `TransferNotesController#current_notes` | A mudança é a ordem do `authorize` e a policy que já existia: o administrador passa nos dois antes e depois, e não há tela diferente para mostrar |
