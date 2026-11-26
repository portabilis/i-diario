# Roteiro E2E: a listagem de professores recusa o formato que não aceita

## Contexto

`GET /teachers` é a listagem de professores em JSON: o diretório `app/views/teachers` só tem
`index.json.jbuilder`, e nenhuma tela linka a rota. Quem abre a URL no navegador, por link, URL
digitada ou robô, manda `Accept` de HTML, e o `respond_to :html` herdado do `ApplicationController`
resolve o formato para HTML.
O responder procura `teachers/index.html.*`, que não existe, e a exceção por template ausente cai
no `rescue_from Exception` do `ApplicationController`: em produção vira redirect para a raiz, com
a notificação no monitoramento de erros; em desenvolvimento, a página de exceção do Rails.

O contrato da rota é só-JSON, como já é o de `/contents`: o pedido que não negocia JSON é recusado
com 406 antes de qualquer consulta, sem corpo e sem notificação, e o pedido de `/teachers.json`
continua entregando a lista.
O pedido que aceita qualquer formato (`*/*`, o do cliente genérico) continua sendo atendido, porque
o controller só declara JSON e a negociação resolve para JSON.

A rota não tem tela: a superfície observável do defeito é a própria resposta da navegação, que é o
que o rastro do monitoramento mostra.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Ao menos dois professores na rede da sessão: é a amostra que o cenário de não regressão exige
  (`professores.length` maior que 1), e com um só o teste falha mesmo com a rota listando.

## Cenários

### Defeito

#### CT-01: a listagem aberta no navegador responde 406 em vez da página de erro

- **Dado que** o usuário está autenticado
- **Quando** abre `GET /teachers` no navegador, sem a extensão `.json`
- **Então** a navegação recebe 406 com corpo vazio, sem a página de erro por template ausente e
  sem redirecionar para outra rota

Oráculo: o status e o corpo da resposta da própria navegação. Com um responder que aceite HTML, a
action roda, o responder procura o template `teachers/index.html.*` e a resposta sai com status
500 e a página de exceção ("Template is missing"); no ambiente com o `rescue_from Exception`
ativo, a navegação termina na raiz, com a mensagem genérica. A recusa de formato chega antes do
corpo da action e devolve 406 sem corpo, e é o par status + corpo vazio que separa os dois estados.

**Detalhes Técnicos:**

- URL: `<baseURL>/teachers`, sem extensão, com o `Accept` que o navegador manda
- Resposta: `page.goto(url)` devolve a resposta da navegação; `status()` tem de ser 406
- Corpo: `await resposta.text()` vazio, porque a recusa não renderiza nada
- A navegação é de documento (`response.request().isNavigationRequest()`), não um XHR

### Não regressão

#### CT-02: o pedido de JSON continua entregando a lista

- **Dado que** a rede tem professores e o usuário está autenticado
- **Quando** abre `GET /teachers.json`
- **Então** a rota responde 200 com a lista de professores

Oráculo: o status e o corpo JSON da resposta. A recusa de formato não pode alcançar o caminho que
as telas usam: o controller passou a declarar só JSON, e um `respond_to` que recusasse demais ou um
`before_action` que valesse para a classe inteira derrubaria a listagem em vez de só recusar o HTML.
A lista tem de vir com professor e com a chave `name`, que é o que o select2 e a busca leem.

**Detalhes Técnicos:**

- URL: `<baseURL>/teachers.json`
- Resposta: `page.goto(url)` devolve a resposta do documento; `status()` tem de ser 200
- Corpo: `JSON.parse(await resposta.text())`, lista de `{ id, name, api_code, value }`
- Asserções: a lista tem mais de um registro, e o primeiro traz `name` preenchido

## Autovalidação do roteiro

Cobertura: os dois critérios do pedido ("quem abre a rota no navegador recebe recusa de formato em
vez da página de erro" e "o pedido de JSON continua listando") têm um `CT` cada.
Aderência: CT-01 rastreia o critério da recusa; CT-02 rastreia o critério da listagem que continua
valendo, e é o guarda da correção que recusasse a rota inteira.
Navegabilidade: as duas URLs foram percorridas na tela do run antes de virarem spec, com a sessão
de `spec/e2e/.auth/user.json`, e a página mostrada em `/teachers` é a resposta do próprio servidor
(406 sem corpo, que o navegador exibe como página de erro HTTP).
Contadores: 2 cenários, 2 verificados na tela, 0 não verificados, 0 lacunas.

| Achado | Decisão | Evidência |
|---|---|---|
| A rota não tem tela, então não há o que renderizar nem campo a preencher | O cenário é a própria navegação, com o status e o corpo da resposta como oráculo | `app/views/teachers/` só tem `index.json.jbuilder` |
| Em desenvolvimento o `rescue_from Exception` não age, e a exceção vira a página de exceção do Rails | O spec não depende de qual das duas formas o erro toma: ele exige 406, e as duas falham | `app/controllers/application_controller.rb:11-13` |
| O `respond_to :json` poderia recusar demais e derrubar o caminho de JSON | CT-02 guarda a listagem em `.json`, que é o que as telas consomem | `spec/e2e/busca-textual-listagem-conteudos.spec.js:44-62` já lê `/teachers.json` |
| `/teachers.html` explícito | Fora do roteiro: a recusa é a mesma 406, e o app não tem chamador que peça a extensão | `config/routes.rb:98-102` |
| O `select2` do mesmo controller | Sem cenário próprio: ele renderiza JSON direto, sem passar pelo `respond_with`, então a troca do `respond_to` não o alcança | `app/controllers/teachers_controller.rb` |

## Divergências contra o critério de aceite

Nenhuma: a navegação para `/teachers` recebe 406 com corpo vazio, e `/teachers.json` continua
respondendo 200 com a lista de professores.
