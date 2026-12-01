# Roteiro E2E: alcance da turma e da disciplina no lançamento conceitual em lote

## Contexto

O lançamento conceitual em lote tem três ações que gravam ou apagam pela turma e, em duas delas,
pela disciplina que chegam no pedido: `create` (o "Editar" da linha monta o lançamento da etapa),
`create_or_update_multiple` (o "Salvar" do formulário de valores) e `destroy_multiple` (o
"Excluir" da linha).

O Pundit do projeto autoriza a feature da tela, não o registro. As três ações de escrita passam
pelo mesmo `before_action` (`app/controllers/conceptual_exams_in_batchs_controller.rb`), que roda
antes de a turma do pedido ser carregada:

- `authorize ConceptualExam, :update?`, que é a permissão que a listagem já usa para mostrar os
  botões;
- `authorize_classroom_reach`, do concern `ClassroomReach`
  (`app/controllers/concerns/classroom_reach.rb`): administrador alcança qualquer turma, servidor
  alcança as turmas da unidade do papel atual e professor alcança as turmas de
  `teacher_discipline_classrooms`. Quem está fora do alcance volta para a tela inicial, com o
  flash "Você não tem mais vínculo com esta turma. Para corrigir algum lançamento, procure a
  secretaria da escola." para o professor (`pundit.classroom_reach.teacher_without_link`) e com o
  flash padrão do Pundit ("Você não possui permissão para realizar esta ação.") para o servidor.

O "Salvar" e o "Excluir" também recusam disciplina diferente da do perfil do usuário: o lote só
monta conceitos da disciplina do perfil, então disciplina diferente no pedido não veio da tela, e
o envio inteiro volta para a tela inicial com o flash padrão do Pundit, sem gravar nem apagar
nada.

Além da disciplina que chega no pedido, o lote grava sempre a disciplina do perfil, e a turma do
pedido precisa ter o vínculo do professor nessa disciplina. A guarda tem duas partes:

- o seletor de turma do formulário novo (`classrooms_by_current_profile`) lista só as turmas da
  unidade em que o professor do perfil leciona a disciplina do perfil, no mesmo vínculo;
- `authorize_profile_discipline_in_classroom` recusa, para usuário com papel de professor, a turma
  em que esse vínculo não existe. Administrador e servidor ficam no alcance do `ClassroomReach`,
  que é o caminho de quem lança em nome de outro com autorização da escola.

Sem a guarda, o professor escolhe no lote uma turma em que leciona outra disciplina e o lote grava
ou apaga conceito da disciplina do perfil nela: o conceito nunca vai para o i-Educar quando ninguém
leciona essa disciplina na turma, ou sobrescreve o de outro professor quando alguém leciona.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão do professor em `spec/e2e/.auth/teacher.json`, gravada pelo projeto `setup` do Playwright
  com `E2E_TEACHER_EMAIL` definida (não recriar o login)
- Turma e disciplina correntes no perfil do usuário, com professor corrente, senão os
  `before_action` do controller devolvem para a tela inicial antes de qualquer ação
- O professor é semeado pelo `rake e2e:seed`: o vínculo dele com a turma em
  `teacher_discipline_classrooms` tem `allow_absence_by_discipline` maior que zero, sem o que
  `require_specific_teacher` fecha o controller inteiro e nenhuma rota do lote abre
- Para o CT-04 e o CT-05, um professor cuja disciplina do perfil esteja em uma única turma da
  unidade, e as outras turmas dele na unidade só por outra disciplina: o seed cria o vínculo em
  uma turma só, então esses dois cenários seguem em `test.fixme`

## Cenários

### Caminho do defeito

#### CT-01: o envio para turma fora do alcance do usuário é recusado

- **Dado que** o usuário abre a listagem do lote e recebe o "Excluir" de uma etapa da turma do
  perfil
- **Quando** o pedido chega com outra turma em `conceptual_exam[classroom_id]`, que o perfil não
  alcança
- **Então** a resposta termina na tela inicial com o flash de falta de vínculo, e nenhum conceito
  é apagado

Oráculo: o destino da resposta e o corpo da página inicial. Com o alcance por turma, a resposta é
o redirecionamento para a raiz, que é como o `rescue_from Pundit::NotAuthorizedError` responde,
com o flash no corpo da página; sem a guarda, o mesmo pedido termina na listagem com a mensagem
de sucesso e com os conceitos da disciplina do perfil na etapa apagados.
Para o professor, o `authorize_classroom_reach` levanta `TeacherWithoutLink`
(`app/controllers/concerns/classroom_reach.rb:21`), e a mensagem é a do vínculo, não a do Pundit.

**Detalhes Técnicos:**
- Listagem: `/diario-de-avaliacoes-conceituais-em-lote`, com a tabela `#resources` e as linhas de
  `#resources-tbody`
- Ação: o link `a.btn-danger` da linha (o tooltip do Bootstrap troca o `title` por
  `data-original-title`), que já carrega `conceptual_exam[classroom_id]`,
  `conceptual_exam[step_id]`, `conceptual_exam[step_number]`, `conceptual_exam[recorded_at]` e
  `conceptual_exam[discipline_id]` na query string
- Pedido: troca de `conceptual_exam[classroom_id]` por uma turma fora do alcance e `fetch` com
  `method: 'DELETE'` de dentro da página, que herda o cookie da sessão e segue o redirecionamento
- O `fetch` manda o `X-CSRF-Token` de `meta[name="csrf-token"]`: sem ele o
  `protect_from_forgery with: :null_session` (`app/controllers/application_controller.rb:31`)
  derruba a sessão e a resposta é a tela de login, não a raiz
- Asserções: `redirected` verdadeiro, `new URL(resposta.url).pathname === '/'` e o corpo da
  resposta contendo "Você não tem mais vínculo com esta turma."

#### CT-02: o envio com disciplina diferente da do perfil é recusado no "Salvar"

- **Dado que** o usuário abre o lançamento de uma etapa da turma do perfil pelo "Editar"
- **Quando** o formulário é enviado com `conceptual_exam_values_attributes` de uma disciplina que
  não é a do perfil
- **Então** a resposta termina na tela inicial com o flash padrão do Pundit, e o conceito dessa
  disciplina no lançamento não muda

Oráculo: o destino da resposta e o valor gravado, relido na listagem. Com a conferência da
disciplina, a resposta é o redirecionamento para a raiz e o valor da disciplina do perfil
continua o que estava; sem ela, o mesmo pedido volta para a listagem com a mensagem de sucesso e
o valor da disciplina do pedido é gravado.

Não automatizado: o lançamento em lote só monta a disciplina do perfil, e nenhuma tela nem
endpoint do app lista as disciplinas da turma, então o spec não tem de onde tirar um id de
disciplina que não seja o do perfil sem fixar id no arquivo. Fica coberto pelo spec de controller
(`spec/controllers/conceptual_exams_in_batchs_controller_spec.rb`).

**Detalhes Técnicos:**
- Lançamento: o link `a.btn-success` da linha, que é um `POST` para a própria listagem e renderiza
  `form.smart-form.conceptual_exam` com `#conceptual_exam_values_table`
- Campos do envio: `conceptual_exam[classroom_id]`, `conceptual_exam[step_id]`,
  `conceptual_exam[recorded_at]` e `conceptual_exam_values_attributes[<n>][discipline_id]`, em um
  `PUT` para `/diario-de-avaliacoes-conceituais-em-lote/create_or_update_multiple`
- Asserções: `redirected` verdadeiro, caminho final `/` e o corpo da resposta contendo "Você não
  possui permissão para realizar esta ação."

### Não regressão

#### CT-03: o lançamento legítimo continua gravando pela tela

- **Dado que** o professor vinculado à turma abre a listagem do lote
- **Quando** abre o lançamento de uma etapa pelo "Editar" e envia o formulário de valores como
  está
- **Então** a resposta volta para a listagem com "Avaliações conceituais foram criadas ou
  atualizadas com sucesso!", e o lançamento continua na etapa

Oráculo: o flash da listagem depois do envio. A permissão da tela e o alcance da turma rodam
antes de qualquer escrita: se eles recusassem a turma do próprio perfil ou a disciplina do próprio
perfil, o envio legítimo passaria a voltar para a tela inicial com falta de permissão, e o
professor perderia a tela.

**Detalhes Técnicos:**
- Lançamento: o mesmo do CT-02
- Envio: o botão `input[type="submit"]` do formulário, sem alterar valor nenhum
- Asserções: caminho final `/diario-de-avaliacoes-conceituais-em-lote` e o flash
  `#flash-messages .alert` com a mensagem de sucesso

### A disciplina do perfil no seletor de turma

#### CT-04: o seletor de turma não oferece a turma em que o professor leciona outra disciplina

- **Dado que** o perfil do professor está na disciplina X, que ele leciona em uma única turma da
  unidade, e as outras turmas dele na unidade só por outra disciplina
- **Quando** ele abre o formulário do lançamento em lote
- **Então** o seletor de turma oferece só a turma em que o vínculo dele é na disciplina X

Oráculo: as opções que o seletor de turma do formulário novo recebe. O `Select2Input` do projeto
não renderiza um `<select>`: ele escreve um campo oculto com as opções serializadas em
`data-elements`, e é delas que sai a lista que a tela oferece. Com o defeito, a turma em que o
professor só leciona outra disciplina está na lista, e o lançamento da disciplina X sai na turma
errada. Com o conserto, a lista tem uma turma só.

**Detalhes Técnicos:**
- Formulário: `/diario-de-avaliacoes-conceituais-em-lote/novo`, com
  `form.smart-form.conceptual_exam`
- Seletor: `#conceptual_exam_classroom_id`, um campo oculto do `Select2Input`
  (`app/inputs/select2_input.rb`) com as opções em `data-elements`, no formato `{ id, name, text }`
  e a opção em branco de id `empty` na frente
- Asserção: a lista sem a opção `empty` tem uma turma

#### CT-05: o envio para a turma em que o professor leciona outra disciplina é recusado

- **Dado que** o professor abre a listagem do lote e recebe o "Excluir" de uma etapa da turma do
  perfil
- **Quando** o pedido chega com uma turma em que o vínculo dele é só em outra disciplina
- **Então** a resposta termina na tela inicial com o flash padrão do Pundit, e nenhum conceito é
  apagado

Oráculo: o destino da resposta e o corpo da página inicial, como no CT-01. É a metade do conserto
que fica no servidor: o seletor já não oferece a turma, e o pedido de aba antiga ou montado à mão
não pode gravar por ela.

**Detalhes Técnicos:**
- Pedido: o mesmo do CT-01, com a turma trocada por uma em que o vínculo do professor é só em outra
  disciplina
- Asserções: `redirected` verdadeiro, caminho final `/` e o corpo da resposta contendo "Você não
  possui permissão para realizar esta ação."

## Navegação desta fase

Conferido na tela com a sessão do professor semeado, na turma "3° Ano 1 - M" (2026):

- `/diario-de-avaliacoes-conceituais-em-lote` lista a etapa do perfil, e o "Excluir" da linha leva
  `conceptual_exam[classroom_id]`, `conceptual_exam[discipline_id]`, `conceptual_exam[recorded_at]`,
  `conceptual_exam[step_id]` e `conceptual_exam[step_number]` na query string, que é o pedido do CT-01 com outra
  turma;
- o "Editar" abre o formulário de valores da turma do perfil, com `form.smart-form.conceptual_exam`
  e `#conceptual_exam_values_table`, que é o envio do CT-03.

## Autovalidação do roteiro

- Critérios cobertos por cenário escrito: 5 de 5 (CT-01 para o alcance da turma, CT-02 para a
  disciplina do perfil no pedido, CT-03 para a não regressão do caminho legítimo, CT-04 para o
  seletor de turma e CT-05 para a recusa da turma sem vínculo na disciplina do perfil).
- Cenários com rastreio a um critério: 5 de 5.
- Cenários navegados: 2 de 5, a listagem do lote e o formulário de valores, que são as telas dos
  dois pedidos de escrita. Os pedidos do CT-01 e do CT-03 são exercitados pelos specs, contra o app
  do run.
- Cenários automatizados: CT-01 e CT-03. O CT-02, o CT-04 e o CT-05 ficam cobertos pelo spec de
  controller.
- Divergências contra o critério de aceite: nenhuma.

| Achado | Decisão | Evidência |
|---|---|---|
| O alcance por turma começa com `return if current_user.administrator?`, e o administrador passa antes de qualquer consulta | O CT-01 roda com a sessão do professor semeado, que é quem chega ao `TeacherWithoutLink` | `app/controllers/concerns/classroom_reach.rb:19-25` e `spec/e2e/support/teacher.js` |
| Nenhuma tela nem endpoint do app lista as disciplinas da turma | O CT-02 é declarado como não automatizado, sem fixar id de disciplina no spec, e fica no spec de controller | rotas do app e o formulário de `edit_multiple`, que renderiza só a disciplina do perfil |
| O "Excluir" da linha é destrutivo: apaga os conceitos da disciplina do perfil na etapa quando o pedido não é recusado antes | O cenário de exclusão legítima fica fora da automação, e o CT-01 troca a turma do pedido, que é recusada antes de qualquer escrita | `app/services/conceptual_exams_in_batchs/destroy_multiple.rb` |
| O professor semeado tem vínculo com uma única turma, nas duas disciplinas dela | O CT-04 e o CT-05 ficam em `test.fixme` até o seed criar uma segunda turma com vínculo só na outra disciplina; o spec de controller cobre os dois | `app/services/e2e_teacher_seeder.rb` (`seed_links`) |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Exclusão legítima pela etapa, com a mensagem de sucesso | O clique apaga conceito de aluno no lançamento semeado, e a listagem não distingue a etapa com conceito da etapa sem conceito antes do clique |
| Envio com disciplina diferente da do perfil pela tela | Depende de um id de disciplina que nenhuma tela do app oferece; coberto por spec de controller |
| Recusa do papel sem a permissão da tela | Depende de um papel sem `conceptual_exams`, que a base de demonstração não tem; coberto por spec de controller |
