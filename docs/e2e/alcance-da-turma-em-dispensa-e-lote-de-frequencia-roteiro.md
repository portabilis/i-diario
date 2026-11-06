# Roteiro E2E: alcance da turma na dispensa e no lote de frequência

## Contexto

Algumas ações de nota e de frequência recebem o registro ou a turma pelo parâmetro da requisição e
respondem por ele sem conferir se o usuário alcança a turma.
A correção anterior do mesmo tema fechou as ações principais com o concern `ClassroomReach`
(`app/controllers/concerns/classroom_reach.rb`); estas ficaram de fora dela.

Para quem usa a tela com vínculo com a turma, nada muda: a mudança aparece no que a tela grava
quando a requisição traz a avaliação de outro diário.
A dispensa de aluno (`DailyNotesController#exempt_students`) e o desfazer da dispensa
(`#undo_exemption`) passam a usar a avaliação da nota aberta, e não a que vem no formulário.
Antes disso, a dispensa gravava na avaliação do parâmetro e o aluno aparecia sem dispensa na nota
que o professor estava editando.

O resto do card são autorizações que não mudam o que o usuário com vínculo vê: a policy e o
alcance da turma na busca de notas lançadas (`#search`), o alcance da turma nas quatro ações da
nota de transferência, e a policy e o alcance de cada turma do lote de frequência
(`DailyFrequenciesController#destroy_multiple` e `#history_multiple`).
O roteiro cobre as duas primeiras com o comportamento visível e confere que o caminho legítimo
continua abrindo o histórico do lote e respondendo a busca.

## Escopo desta rodada

Estas ações recebem o registro pelo id da requisição e conferem o alcance da turma do registro,
além da permissão da tela:

- o histórico de uma frequência (`DailyFrequenciesController#history`);
- o histórico e o histórico do lote da tela de frequência em lote
  (`DailyFrequenciesInBatchsController#history` e `#history_multiple`), que exige também a
  permissão de leitura da frequência;
- editar, atualizar, excluir e o histórico da dispensa de avaliação
  (`AvaliationExemptionsController`).

Nada disso muda o que o usuário com vínculo vê.
A recusa alcança o professor sem vínculo com a turma do registro, que recebe a mensagem de procurar
a secretaria, e o perfil cujo papel não alcança aquela turma, como o servidor de outra unidade,
que recebe a recusa padrão da tela.
O que o roteiro cobre é a não regressão do caminho legítimo de cada tela que as ações servem, que é
o que a restrição nova poderia quebrar por excesso.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter turma, disciplina e ano letivo correntes: sem eles os
  `before_action` dos controllers redirecionam para a tela inicial e o roteiro mede outra coisa
- A turma do perfil precisa de pelo menos dois diários de avaliação na listagem, e de um deles
  com alunos na tela e sem nota gravada, que é o diário usado na dispensa
- O calendário da turma precisa de pelo menos um dia letivo com frequência gravada, que é o que
  oferece o histórico do lote
- A turma e a disciplina do perfil precisam de aula alocada no quadro de aulas, e o dia escolhido
  precisa de frequência gravada em todas as aulas dele, que é o que oferece o histórico do lote da
  tela de frequência em lote

## Cenários

### Caminho do defeito

#### CT-01: a dispensa grava a avaliação da nota, não a que vem na requisição

- **Dado que** o usuário abre a edição de um diário da turma que tem alunos na tela e nenhuma nota
  gravada
- **Quando** dispensa um aluno pelo modal da tela, com o campo escondido da avaliação trocado pela
  avaliação de outro diário da mesma turma
- **Então** o aluno aparece como dispensado na nota aberta

Oráculo: a linha do aluno na edição do diário, renderizada pelo servidor a partir do registro
gravado - o badge "Dispensado", o campo da nota somente leitura com o placeholder "Dispensado", o
botão "Desfazer" no lugar do "Dispensar" e o checkbox de seleção desabilitado.
Antes da correção a dispensa cai na avaliação enviada no campo escondido, o aluno não tem dispensa
na avaliação da nota aberta e a linha continua normal: sem badge, com a nota editável e com o
botão "Dispensar".

**Detalhes Técnicos:**
- Diário: a primeira linha da lista de `/diario-de-avaliacoes` cuja edição tem aluno na tela
  (`tr.student-tr`) e nenhum `input[name$="[id]"]` com valor, que é o diário sem registro de nota
  gravado
- Avaliação alheia: o `#exemption_avaliation_id` da edição de outro diário da mesma lista
- Dispensa: clique no `#do_undo_exemption_<aluno>`, troca do valor de `#exemption_avaliation_id`,
  motivo digitado (o botão de enviar só sai de desabilitado no `keyup`) e envio pelo
  `#exemption-modal button[type=submit]`
- Asserções: na releitura da edição, `tr.student-tr` do aluno traz o texto do
  `.student-status-badges` igual a "Dispensado", `placeholder` "Dispensado", `readOnly` verdadeiro,
  `title` do link "Desfazer" e o checkbox desabilitado
- Limpeza: o `afterEach` desfaz a dispensa pela avaliação da nota e pela avaliação alheia, que é a
  que atende os dois lados da correção, e o diário escolhido não tem registro de nota, então nada
  de nota é reescrito

#### CT-02: o desfazer da dispensa usa a avaliação da nota, não a que vem na requisição

- **Dado que** o aluno do diário está dispensado
- **Quando** o usuário desfaz a dispensa com o `avaliation_id` do link trocado pela avaliação de
  outro diário
- **Então** o aluno volta a ficar disponível na nota aberta

Oráculo: a mesma linha do aluno, agora sem o badge, com o campo da nota editável e sem placeholder,
o botão "Dispensar" de volta e o checkbox habilitado.
Antes da correção o desfazer procura a dispensa pela avaliação enviada no link, não encontra nada
e devolve a tela como estava: o aluno continua dispensado.

**Detalhes Técnicos:**
- Dispensa do cenário: a mesma do CT-01, com a avaliação da própria nota
- Desfazer: o `href` do `#do_undo_exemption_<aluno>` é reescrito com a avaliação alheia no
  `avaliation_id` antes do clique, e o `fetch` da resposta JS é aguardado
- Asserções: na releitura da edição, badge vazio, `placeholder` diferente de "Dispensado",
  `readOnly` falso, `title` do link "Dispensar" e checkbox habilitado
- Limpeza: a mesma do CT-01

### Não regressão

#### CT-03: o histórico do lote de frequência continua abrindo para quem alcança a turma

- **Dado que** o usuário monta o lote de frequência de um dia com frequência gravada na turma do
  perfil
- **Quando** clica em "Histórico"
- **Então** a tela do histórico do lote abre com as frequências pedidas

Oráculo: o endereço final da navegação e o conteúdo da página do histórico - um bloco por
frequência do lote, com a tabela de alterações ou o aviso "Nenhuma alteração realizada.".
A autorização nova (`authorize(DailyFrequency, :history?)` mais o alcance de cada turma do lote)
recusada terminaria na raiz do app, sem nenhum dos dois blocos.

**Detalhes Técnicos:**
- Lote: `/diario-de-frequencia/novo` com a data de 4 de maio do ano letivo do perfil, todas as
  aulas do select2 e "Carregar"; sem histórico na data, o roteiro avança pelos dias úteis seguintes,
  como o spec `frequencia_justificativa_removida` já faz
- Navegação: o clique no link da tela abre a confirmação "Deseja salvar este lançamento antes de
  sair?", que o roteiro responde com "Continuar sem salvar", a saída que não grava nada
- Asserções: `pathname` igual a `/daily_frequency/history_multiple`, `daily_frequencies_ids` na
  query e ao menos um bloco de histórico na página

#### CT-04: a busca de notas lançadas continua respondendo as notas da turma

- **Dado que** a busca de notas lançadas é o que as telas de recuperação consultam para saber se a
  turma tem nota na etapa
- **Quando** o usuário pede a busca para cada etapa da turma do perfil
- **Então** as respostas são `200` com JSON, sem redirecionamento, e trazem as notas da listagem

Oráculo: status, `content-type` e corpo de cada resposta.
A busca passou a exigir a policy (`DailyNotePolicy#search?`) e a recusar ou recortar a consulta
pela turma do filtro: uma recusa chegaria como redirecionamento para a raiz, que não é JSON e não
traz nota.

**Detalhes Técnicos:**
- Parâmetros: `#daily_note_classroom_id`, `#daily_note_unity_id` e `#daily_note_discipline_id` de
  `/diario-de-avaliacoes/novo`, e as etapas de `/daily_notes/fetch_steps.json?classroom_id=<turma>`
- Requisição: `fetch` de dentro da página, que herda o cookie da sessão e segue redirecionamento
- Asserções: `status` `200`, `redirected` falso e `content-type` JSON em todas as etapas, e ao menos
  uma nota da lista de `/diario-de-avaliacoes` no conjunto devolvido

### Não verificável neste run

#### CT-05: o usuário sem vínculo com a turma é recusado nas ações do card

- **Dado que** um professor sem vínculo ativo com a turma, ou um servidor de outra unidade, envia
  uma requisição de dispensa, de desfazer, de busca, de histórico do lote ou de nota de
  transferência com a turma fora do alcance dele
- **Quando** a requisição chega ao controller
- **Então** a resposta é o redirecionamento para a tela inicial com o flash de recusa, e nenhum
  registro é alterado

Não verificado: a recusa depende de um perfil que não alcança a turma, e a única sessão disponível
neste run é a do usuário administrador, que passa pela checagem antes de qualquer consulta (o
`authorize_classroom_reach` começa com `return if current_user.administrator?`, em
`app/controllers/concerns/classroom_reach.rb:19`).
A base de demonstração não tem login de professor com senha conhecida, e trocar o perfil pela tela
é escrita na base que o resto da suíte usa.
Os casos de recusa ficam cobertos pelos specs de controller do card
(`spec/controllers/daily_notes_controller_spec.rb`, `spec/controllers/daily_frequencies_controller_spec.rb`
e `spec/controllers/transfer_notes_controller_spec.rb`).

#### CT-06: a nota de transferência continua abrindo para quem alcança a turma

- **Dado que** o usuário abre a edição e o histórico de uma nota de transferência
- **Quando** a requisição chega com o alcance da turma conferido
- **Então** a tela abre como antes

Não verificado: as duas notas de transferência da base de demonstração estão numa turma do ano
letivo anterior (2025), que não aparece na listagem da tela para o perfil do ano corrente, e o
formulário delas não tem aluno.
Sem percurso pela tela, o cenário só teria um endereço fixo e uma tela vazia.
O caminho legítimo fica coberto por `spec/controllers/transfer_notes_controller_spec.rb`, que
exercita o professor vinculado na mesma action.

### Não regressão das ações desta rodada

#### CT-07: o histórico da frequência em lote continua abrindo para quem alcança a turma

- **Dado que** o usuário monta o lote da tela de frequência em lote num dia com aula alocada no
  quadro de aulas e frequência já gravada na turma do perfil
- **Quando** clica em "Histórico"
- **Então** a tela do histórico do lote abre com as frequências pedidas

Oráculo: o endereço final da navegação e o conteúdo da página do histórico - um bloco por
frequência do lote, com a tabela de alterações ou o aviso "Nenhuma alteração realizada.".
A conferência do alcance de cada turma do lote, recusada, terminaria na raiz do app, sem nenhum
dos dois blocos, e a permissão de leitura da frequência que a action exige agora cairia no flash
padrão de recusa.

**Detalhes Técnicos:**
- Lote: `/frequencia-em-lote/novo` com a turma, a disciplina e o dia que o formulário já traz do
  perfil, "Carregar" e o lote carregado em `/frequencia-em-lote/create_or_update_multiple`
- Dia: o lote só carrega em dia com aula alocada no quadro de aulas do professor do perfil, e o
  "Histórico" só aparece quando toda aula do dia já tem frequência gravada; o roteiro tenta as
  datas com essas duas condições no ano letivo do perfil, da mais recente para a mais antiga
- Asserções: `pathname` igual a `/frequencia-em-lote/history_multiple`, `daily_frequencies_ids` na
  query e ao menos um bloco de histórico na página

#### CT-08: o histórico de uma frequência continua abrindo para quem alcança a turma

- **Dado que** uma frequência da turma do perfil, pelo id que o histórico do lote expõe
- **Quando** o usuário abre o histórico dela
- **Então** a página do histórico abre com a tabela de alterações ou o aviso de que não houve
  nenhuma

Oráculo: o endereço final e o bloco de histórico da página. A action confere o alcance da turma do
registro, e a recusa terminaria na raiz do app.

**Detalhes Técnicos:**
- Ids: os `daily_frequencies_ids[]` do link "Histórico" do lote da tela de frequência em lote
- Navegação: `/daily_frequencies/<id>/history`, que não tem link próprio em tela
- Asserções: `pathname` igual ao endereço pedido e ao menos um bloco de histórico na página

### Não verificável deste recorte

#### CT-09: o professor sem vínculo é recusado no histórico da frequência, no lote em lote e nas
quatro ações da dispensa de avaliação

- **Dado que** um professor sem vínculo ativo com a turma do registro envia a requisição com o id
  de uma frequência ou de uma dispensa de outra turma
- **Quando** a requisição chega ao controller
- **Então** a resposta é o redirecionamento para a tela inicial com o flash de recusa, e nenhum
  registro é lido nem apagado

Não verificado: é a mesma limitação do CT-05 - a recusa depende de um perfil que não alcança a
turma, e a única sessão deste run é a do administrador, que a checagem libera antes de qualquer
consulta (`app/controllers/concerns/classroom_reach.rb:19`).
A base de demonstração não tem login de professor com senha conhecida.
Os casos de recusa ficam cobertos por `spec/controllers/daily_frequencies_controller_spec.rb`,
`spec/controllers/daily_frequencies_in_batchs_controller_spec.rb` e
`spec/controllers/avaliation_exemptions_controller_spec.rb`.

#### CT-10: a edição e o histórico da dispensa de avaliação continuam abrindo para quem alcança a
turma

- **Dado que** o usuário abre a edição de uma dispensa pela lista da tela e o histórico dela pelo
  botão da edição
- **Quando** a requisição chega com o alcance da turma conferido
- **Então** o formulário e o histórico da dispensa abrem como antes

Não verificado: a lista da dispensa filtra pela turma do perfil, e a turma do perfil deste run não
tem dispensa na base de demonstração - as duas dispensas gravadas são de uma turma do ano letivo
anterior, que a lista não oferece.
Aberto pelo endereço da edição, o formulário da dispensa abre, e o histórico também, mas sem
percurso pela tela o cenário só teria um id fixo, e nenhuma tela liga a edição que a correção
fecha.
O caminho legítimo fica coberto por `spec/controllers/avaliation_exemptions_controller_spec.rb`,
que exercita o professor vinculado nas mesmas actions.

## Autovalidação do roteiro

- Critérios cobertos: 2 de 4 instâncias do pedido com comportamento visível (a dispensa e o
  desfazer), mais a não regressão das outras duas superfícies que a mudança toca (o histórico do
  lote de frequência e a busca de notas lançadas). A recusa por falta de vínculo, que é o critério
  principal do pedido, não se reproduz com a sessão deste run e está declarada em CT-05.
- Recorte desta correção: as ações do histórico da frequência, do lote em lote e da dispensa têm
  duas telas com caminho legítimo exercitável neste run (CT-07 e CT-08); a recusa delas está em
  CT-09 e a dispensa em tela em CT-10, as duas declaradas não verificáveis.
- Cenários: 10 no total - 6 automatizados (CT-01 a CT-04, CT-07 e CT-08), que rastreiam uma
  instância do pedido, e 4 não verificáveis (CT-05, CT-06, CT-09 e CT-10).
- Cenários não verificáveis: 4, declarados com o motivo.

| Achado | Decisão | Evidência |
|---|---|---|
| Nenhum perfil disponível alcança "fora do alcance da turma": o usuário do `.env.e2e` é administrador e o `authorize_classroom_reach` retorna antes de consultar | A recusa por turma sai da automação e fica coberta por spec de controller; o que a tela prova é o efeito da dispensa na avaliação da nota | `app/controllers/concerns/classroom_reach.rb:19` |
| A dispensa zera a nota do aluno (`delete_note`) e o diário com alunos da turma lista quatro alunos com nota gravada | O CT-01 e o CT-02 usam o diário que tem aluno na tela e nenhum registro de nota, e a dispensa vira um caminho sem escrita de nota | `app/controllers/daily_notes_controller.rb:347-351` e `input[name$="[id]"]` vazio na edição do diário |
| O `onclick` das telas de lote pergunta se o lançamento deve ser salvo antes de sair | O CT-03 responde "Continuar sem salvar", que navega sem gravar | `app/assets/javascripts/views/daily_frequencies/edit_multiple.js:54-77` e `:83` |
| A base não tem data de frequência gravada garantida para o ano letivo | O CT-03 começa em 4 de maio do ano letivo e avança pelos dias úteis até achar lote com histórico, ancorado no mesmo dia que `frequencia_justificativa_removida.spec.js` usa | `spec/e2e/frequencia_justificativa_removida.spec.js:187` |
| O diário de avaliações da turma só lista as etapas com nota lançada, e a busca é por etapa | O CT-04 percorre todas as etapas da turma e cobra a nota da listagem no conjunto das respostas | `/diario-de-avaliacoes` (quatro diários) e `{"daily_notes":[]}` nas duas primeiras etapas |
| A numeração `CT-01` a `CT-04` já existe no roteiro do card anterior do mesmo tema | Este roteiro é de outro card e numera do começo, como os demais specs do diretório, e o roteiro anterior continua sendo a referência das ações que ele cobre | `docs/e2e/alcance-da-turma-em-notas-roteiro.md` |
| O lote da tela de frequência em lote só carrega em dia com aula alocada no quadro de aulas, e o "Histórico" só aparece quando toda aula do dia tem frequência gravada | O CT-07 e o CT-08 tentam as datas com as duas condições no ano letivo do perfil, da mais recente para a mais antiga, e pulam se nenhuma servir | `/frequencia-em-lote/create_or_update_multiple` e `allocation_dates` em `app/controllers/daily_frequencies_in_batchs_controller.rb:562` |
| O histórico de uma frequência em lote (`/daily_frequencies_in_batchs/<id>/history`) responde 500 com `NoMethodError: undefined method 'all_audits' for nil` | Fora do roteiro: a tela não tem link para ele e o erro existe também sem a mudança; entra como pendência, e o histórico de uma frequência fica coberto pelo CT-08, que usa a action do diário | `app/views/application/history.html.erb:2` |
| A lista da dispensa filtra pela turma do perfil, e as duas dispensas da base são de uma turma do ano letivo anterior | A dispensa em tela sai da automação e fica em CT-10, com o caminho legítimo coberto pelo spec de controller | `app/controllers/avaliation_exemptions_controller.rb:14-22` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Exclusão do lote de frequência (`destroy_multiple`) | Apaga frequência gravada da base de demonstração, e o roteiro não roda cenário destrutivo. A recusa e o caminho legítimo ficam no spec de controller |
| Recusa do professor sem vínculo e do servidor de outra unidade em cada ação | Depende de um perfil sem o alcance, que este run não tem |
| Edição e exclusão da nota de transferência | As notas da base são de turma do ano letivo anterior, e a tela não é alcançável pela listagem do perfil |
| `DailyNotesController#search` recusando quem não tem nenhuma das features da busca | Mesmo motivo da recusa por alcance, e a policy é coberta por spec de controller |
| Histórico de uma frequência em lote (`/daily_frequencies_in_batchs/<id>/history`) | A action responde 500 na base, com e sem a mudança: `resource` chega nulo ao template. Não tem link em tela, e o histórico de uma frequência fica coberto pelo CT-08 |
