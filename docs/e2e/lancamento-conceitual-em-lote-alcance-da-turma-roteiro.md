# Roteiro E2E: alcance da turma e da disciplina no lançamento conceitual em lote

## Contexto

O lançamento conceitual em lote tem três ações que gravam ou apagam pela turma e, em duas delas,
pela disciplina que chegam no pedido: `create` (o "Editar" da linha monta o lançamento da etapa),
`create_or_update_multiple` (o "Salvar" do formulário de valores) e `destroy_multiple` (o
"Excluir" da linha).

O Pundit do projeto autoriza a feature da tela, não o registro: a listagem e o `new` passavam por
`authorize`, e as três ações de escrita, não. Com isso, a turma vinha de
`conceptual_exam[classroom_id]` e era buscada por `Classroom.find`, e a exclusão apagava os
conceitos da disciplina enviada em todos os lançamentos da turma e da etapa enviadas.

Depois da correção, as três ações passam pelo mesmo `before_action`
(`app/controllers/conceptual_exams_in_batchs_controller.rb`):

- `authorize ConceptualExam, :update?`, que é a permissão que a listagem já usa para mostrar os
  botões;
- `authorize_classroom_reach`, do concern `ClassroomReach`
  (`app/controllers/concerns/classroom_reach.rb`): administrador alcança qualquer turma, servidor
  alcança as turmas da unidade do papel atual e professor alcança as turmas de
  `teacher_discipline_classrooms`. Quem está fora do alcance volta para a tela inicial, com o
  flash "Você não tem mais vínculo com esta turma. Para corrigir algum lançamento, procure a
  secretaria da escola." para o professor e com o flash padrão do Pundit ("Você não possui
  permissão para realizar esta ação.") para o servidor.

O "Salvar" e o "Excluir" também recusam disciplina diferente da do perfil do usuário: o lote só
monta conceitos da disciplina do perfil, então disciplina diferente no pedido não veio da tela, e
o envio inteiro volta para a tela inicial com o flash padrão do Pundit, sem gravar nem apagar
nada.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Turma e disciplina correntes no perfil do usuário, com professor corrente, senão os
  `before_action` do controller devolvem para a tela inicial antes de qualquer ação
- Um vínculo de professor com a turma do perfil em `teacher_discipline_classrooms`, e esse vínculo
  precisa ter `allow_absence_by_discipline` maior que zero: sem ele, `require_specific_teacher`
  fecha o controller inteiro e nenhuma rota do lote abre

## Cenários

### Caminho do defeito

#### CT-01: o envio para turma fora do alcance do usuário é recusado

- **Dado que** o usuário abre a listagem do lote e recebe o "Excluir" de uma etapa da turma do
  perfil
- **Quando** o pedido chega com outra turma em `conceptual_exam[classroom_id]`, que o perfil não
  alcança
- **Então** a resposta termina na tela inicial com o flash padrão do Pundit, e nenhum conceito é
  apagado

Oráculo: o destino da resposta e o corpo da página inicial. Antes da correção a resposta é a
listagem com a mensagem de sucesso (e os conceitos da disciplina do perfil na etapa apagados);
depois dela a resposta é o redirecionamento para a raiz, que é como o `rescue_from
Pundit::NotAuthorizedError` responde, com o flash no corpo da página.

**Detalhes Técnicos:**
- Listagem: `/diario-de-avaliacoes-conceituais-em-lote`, com a tabela `#resources` e as linhas de
  `#resources-tbody`
- Ação: o link `a.btn-danger[title="Excluir"]` da linha, que já carrega
  `conceptual_exam[classroom_id]`, `conceptual_exam[step_id]`, `conceptual_exam[step_number]`,
  `conceptual_exam[recorded_at]` e `conceptual_exam[discipline_id]` na query string
- Pedido: troca de `conceptual_exam[classroom_id]` por uma turma fora do alcance e `fetch` com
  `method: 'DELETE'` de dentro da página, que herda o cookie da sessão e segue o redirecionamento
- Asserções: `redirected` verdadeiro, `new URL(resposta.url).pathname === '/'` e o corpo da
  resposta contendo "Você não possui permissão para realizar esta ação."

#### CT-02: o envio com disciplina diferente da do perfil é recusado no "Salvar"

- **Dado que** o usuário abre o lançamento de uma etapa da turma do perfil pelo "Editar"
- **Quando** o formulário é enviado com `conceptual_exam_values_attributes` de uma disciplina que
  não é a do perfil
- **Então** a resposta termina na tela inicial com o flash padrão do Pundit, e o conceito dessa
  disciplina no lançamento não muda

Oráculo: o destino da resposta e o valor gravado, relido na listagem. Antes da correção a resposta
é a listagem com a mensagem de sucesso e o valor da disciplina do pedido é gravado; depois dela a
resposta é o redirecionamento para a raiz e o valor continua o que estava.

**Detalhes Técnicos:**
- Lançamento: o link `a.btn-success[title="Editar"]` da linha, que é um `POST` para a própria
  listagem e renderiza `form.smart-form.conceptual_exam` com `#conceptual_exam_values_table`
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

### Não verificável neste run

Os três cenários ficaram sem verificação, e o motivo é anterior ao card: a base de demonstração
não abre o lançamento conceitual em lote para ninguém.

`require_specific_teacher` (`app/controllers/conceptual_exams_in_batchs_controller.rb`) roda em
todas as ações do controller e devolve para a tela inicial quando
`teacher_discipline_classrooms.allow_absence_by_discipline` do vínculo do professor corrente com a
turma do perfil é zero. A base de demonstração não tem nenhum vínculo com essa permissão:

- `select count(*) from teacher_discipline_classrooms where allow_absence_by_discipline >= 1`
  devolve `0` no banco do tenant `idiario_demo_9624`;
- o usuário do `.env.e2e` (id 1) é administrador, com professor assumido de id 7 e turma do perfil
  de id 136, e o vínculo desse professor com essa turma tem `allow_absence_by_discipline = 0`;
- na navegação, `/diario-de-avaliacoes-conceituais-em-lote` e
  `/diario-de-avaliacoes-conceituais-em-lote/novo` respondem com a tela inicial e o flash "Este
  recurso foi desenvolvido apenas para professores de áreas especificas".

Como consequência, o `before_action` do card nunca chega a rodar neste ambiente, e nenhum dos
cenários distingue o comportamento com e sem o conserto. Criar o vínculo que falta é escrita na
base de demonstração, e o fluxo do E2E não cria dado.

O CT-01 tem uma segunda barreira, independente da primeira: o alcance por turma começa com
`return if current_user.administrator?`, e a única sessão do ambiente é a do administrador. Trocar
o perfil pela tela é escrita na base de demonstração e não devolve a sessão do arquivo de
autenticação para o resto da suíte.

O CT-02 tem o mesmo bloqueio da tela, mais um: o lançamento em lote só monta a disciplina do
perfil, e nenhuma tela nem endpoint do app lista as disciplinas da turma, então o spec não tem de
onde tirar um id de disciplina que não seja o do perfil sem fixar id no arquivo.

O que fica coberto pelos specs de controller do card
(`spec/controllers/conceptual_exams_in_batchs_controller_spec.rb`): professor sem vínculo com a
turma recusado nas três ações, disciplina diferente da do perfil recusada no "Salvar" e no
"Excluir", papel sem a permissão da tela recusado, e o professor vinculado gravando e excluindo
pela disciplina do perfil.

## Autovalidação do roteiro

- Critérios cobertos por cenário escrito: 3 de 3 (CT-01 para o alcance da turma, CT-02 para a
  disciplina do perfil, CT-03 para a não regressão do caminho legítimo).
- Cenários com rastreio a um critério: 3 de 3.
- Cenários verificáveis neste run: 0 de 3. Os três tentaram a tela e travaram no mesmo ponto, o
  `require_specific_teacher`, com o motivo acima.
- Cenários não verificáveis: 3 de 3, declarados com o motivo.

| Achado | Decisão | Evidência |
|---|---|---|
| A listagem do lote não abre na base de demonstração | Os três cenários entram como não verificáveis na tela; o CT-03 fica no spec com `test.skip` que leva a mensagem observada, e volta a rodar quando a base tiver o vínculo | `teacher_discipline_classrooms` com `allow_absence_by_discipline = 0` para o professor 7 na turma 136, e `0` vínculos com valor maior que zero no banco `idiario_demo_9624`; flash "Este recurso foi desenvolvido apenas para professores de áreas especificas" em `/diario-de-avaliacoes-conceituais-em-lote` |
| O administrador passa pelo alcance por turma antes de qualquer consulta | O CT-01 sai da automação e fica coberto pelo spec de controller | `app/controllers/concerns/classroom_reach.rb:11` e `users.admin = true` para o usuário 1 |
| Nenhuma tela nem endpoint do app lista as disciplinas da turma | O CT-02 é declarado como não verificável, sem fixar id de disciplina no spec | rotas do app e o formulário de `edit_multiple`, que renderiza só a disciplina do perfil |
| O "Excluir" da linha é destrutivo: apaga os conceitos da disciplina do perfil na etapa antes de a correção recusar o pedido | O cenário de exclusão fica de fora da automação, e nada é apagado neste run | `app/services/conceptual_exams_in_batchs/destroy_multiple.rb` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Exclusão legítima pela etapa, com a mensagem de sucesso | O clique apaga conceito de aluno na base de demonstração, e a listagem não distingue a etapa com conceito da etapa sem conceito antes do clique |
| Recusa do professor sem vínculo com a turma | Depende de um perfil de professor, e a única sessão do ambiente é a do administrador; coberto por spec de controller |
| Recusa do papel sem a permissão da tela | Depende de um papel sem `conceptual_exams`, que este run não tem; coberto por spec de controller |
