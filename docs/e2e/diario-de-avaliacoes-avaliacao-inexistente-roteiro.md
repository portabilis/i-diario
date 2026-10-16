# Roteiro E2E: Carregar o diário de avaliações com uma avaliação inexistente

## Contexto

A tela "Diário de avaliações" monta um formulário de Escola, Turma, Disciplina e Avaliação.
Ao clicar em "Carregar", o `create` de `DailyNotesController` procura ou inicializa a nota pela
avaliação escolhida e, quando salva, leva para a edição do diário.

Quando o `avaliation_id` enviado não corresponde a nenhuma avaliação - o caso da avaliação
removida depois de a lista ser carregada na tela, ou de um id inválido no `POST` - o `save`
falha na validação `validates :avaliation, presence: true`. O `create` antigo ainda chamava a
remontagem da lista de alunos antes de responder, e essa remontagem lia o `test_date` de uma
avaliação nula: a resposta era a página de exceção (500), e o professor perdia o formulário.

O contrato é: a mesma requisição volta para o formulário com o erro de validação em
"Avaliação" e com os selects de Turma e Disciplina preenchidos, como na abertura da tela.

Este roteiro cobre o critério de aceite da issue: o `POST` com um `avaliation_id` inexistente
devolve o formulário com a mensagem de validação, e não a tela de erro.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter professor, turma e disciplina correntes, senão o próprio
  `before_action` redireciona para a tela inicial e o roteiro mede a coisa errada

## Cenários

### Caminho do defeito

#### CT-01: avaliação inexistente devolve o formulário com o erro de validação

- **Dado que** o professor está na tela "Diário de avaliações" (`/diario-de-avaliacoes/novo`)
- **Quando** envia o formulário com um `avaliation_id` que não existe (a lista de avaliações
  foi carregada antes e a avaliação saiu do banco nesse meio-tempo, ou o id vem adulterado)
- **Então** a resposta é o formulário de novo diário, com o aviso de campos obrigatórios e a
  mensagem de "Avaliação não pode ficar em branco", e não a página de exceção

Oráculo: o HTML que o navegador renderiza depois do `POST`. Com o defeito, a resposta é a
página de exceção (500) e não existe `form.smart-form` nem `.help-inline` de validação; com o
conserto, a resposta é o formulário com o erro. A URL final é a mesma nos dois casos
(`/diario-de-avaliacoes`), então o oráculo é o conteúdo renderizado, não a URL.

**Detalhes Técnicos:**
- URL do formulário: `/diario-de-avaliacoes/novo`
- URL do `POST`: `/diario-de-avaliacoes` (a que o `form.smart-form` já declara)
- `avaliation_id` inexistente: `999999999`
- Envio: `page.evaluate` que escreve o valor no input `daily_note[avaliation_id]` e chama
  `form.smart-form.submit()`, com `page.waitForNavigation()` na corrida
- Asserções:
  - `page` com URL `.../diario-de-avaliacoes`
  - `form.smart-form` visível
  - `.alert-danger` com "Por favor, verifique os campos obrigatórios e tente novamente."
  - `.help-inline` do grupo do campo `#daily_note_avaliation_id` com "não pode ficar em branco"
  - `document.title` igual a "Diário de avaliações"

#### CT-02: o formulário devolvido volta com a Turma e a Disciplina do usuário

- **Dado que** o professor abriu a tela e anotou a Turma e a Disciplina mostradas
- **Quando** o `POST` com a avaliação inexistente volta para o formulário
- **Então** os selects de Turma e Disciplina continuam mostrando os mesmos valores da abertura
  da tela, e o formulário segue utilizável

Oráculo: o texto de `.select2-chosen` de Turma e Disciplina depois do `POST` é igual ao texto
que a abertura da tela mostra. O ramo de falha do `create` chama `set_options_by_user`, a mesma
preparação da action `new`; sem ela o ramo de professor montaria os selects a partir de
`@classrooms`/`@disciplines` nulos e os campos voltariam vazios.

**Detalhes Técnicos:**
- Valores de referência: lidos em `/diario-de-avaliacoes/novo`, em
  `#s2id_daily_note_classroom_id .select2-chosen` e `#s2id_daily_note_discipline_id .select2-chosen`
- Asserção: igualdade de texto nas duas pontas, mais o campo de Escola preenchido

### Não regressão

#### CT-03: o filtro de avaliação continua carregando a lista de alunos

- **Dado que** o professor está na tela e escolhe uma avaliação existente
- **Quando** clica em "Carregar"
- **Então** é levado para a edição do diário daquela avaliação, como antes do conserto

Fora da automação: enviar uma avaliação existente pode criar um diário quando ainda não existe
um para ela, o que é escrita em dado de demonstração e foge do que um teste de regressão deve
fazer. O ramo de sucesso do `create` fica coberto por spec de controller
(`spec/controllers/daily_notes_controller_spec.rb`, contexto "when the avaliation exists"),
que afirma o `redirect_to` para a edição sem tocar no banco.

## Autovalidação do roteiro

- Critérios cobertos: 1 de 1 (o `POST` com avaliação inexistente devolve o formulário com a
  validação, sem página de exceção). A ausência de fault no monitoramento não é observável pela
  tela e fica coberta pelo spec de controller.
- Cenários com rastreio: 2 de 2 (CT-01 rastreia o critério; CT-02 rastreia a preparação das
  opções do formulário no mesmo ramo). CT-03 sai da automação e está declarado.
- Cenários não verificáveis: nenhum. CT-01 e CT-02 foram navegados no ambiente de demonstração
  do run e o `POST` devolveu o formulário com o erro.

| Achado | Decisão | Evidência |
|---|---|---|
| A URL do `POST` é a mesma na resposta boa e na página de exceção, então "não é a tela de erro" não se prova pela URL | O oráculo é o formulário e o `.help-inline` renderizados; a página de exceção do Rails não tem nenhum dos dois | `app/views/daily_notes/new.html.erb` e resposta observada em `/diario-de-avaliacoes` |
| O input `daily_note[avaliation_id]` volta vazio depois do `POST` (o select2 descarta o valor sem opção correspondente) | O CT-02 não compara o campo de Avaliação; confere o erro de validação, que é o que o usuário vê | `#daily_note_avaliation_id` com `value=""` na resposta do `POST` |
| Um `POST` de avaliação existente pode gravar um diário novo | CT-03 não roda; o ramo de sucesso fica no spec de controller | `spec/controllers/daily_notes_controller_spec.rb`, contexto "when the avaliation exists" |
| O `create` não chama `authorize`, então qualquer usuário com turma corrente chega até aqui | Fora do escopo desta issue, registrado como pendência da fase anterior | pendência "DailyNotesController#create nao passa por policy Pundit" |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Ausência de fault no monitoramento | Não é observável pela tela |
| Avaliação removida em outra aba com o formulário já aberto | É o mesmo `POST` com um id que não resolve; o CT-01 envia esse id direto |
| Ramo de sucesso (avaliação existente leva à edição) | Coberto por spec de controller, sem escrever no banco |
