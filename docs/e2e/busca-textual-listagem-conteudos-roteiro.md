# Roteiro E2E: filtro de texto `q` na listagem de conteúdos

## Contexto

O `ApplicationController` declara o filtro `q` para toda listagem que chama `apply_scopes`. Só
`Student` e `Teacher` definem `search`; chamar `search` nos demais models estoura
`NoMethodError`, que o `rescue_from Exception` converte em 500.

`GET /contents` monta a listagem sobre `Content`, que não tem `search`. O contrato do `q` é o
mesmo que o filtro `filter[...]` segue: o termo que o cadastro não sabe aplicar é ignorado, o
escopo volta intacto (sem o `limit(10)`) e a listagem responde como responderia sem filtro
nenhum.

Nenhuma tela envia `q` para `/contents`: as telas de registro de conteúdo e de plano de aula
mandam `filter[...]`, `merge_objectives_by_code` ou `fetch_for_discipline_records`. A superfície
observável do defeito é a própria rota, que é o que o rastro do monitoramento mostra - uma
requisição direta atendida por `contents#index`.

A mesma rota não tem template HTML. Um pedido que negocia HTML faz o responder procurar
`contents/index.html.erb`, que não existe: em desenvolvimento a resposta é a página de exceção
por template ausente; fora dele, a exceção cai no `rescue_from Exception` do
`ApplicationController` e vira redirect para a raiz com a mensagem genérica. O contrato da rota
é só-JSON: o pedido que não negocia JSON é recusado com 406 antes de qualquer consulta, e o
pedido do autocomplete - mesma URL sem extensão, JSON pelo `Accept` - continua sendo atendido.

Este roteiro cobre os critérios de aceite das issues: com `q` a listagem de conteúdos responde, a
busca textual continua valendo nos cadastros que a têm, e o pedido que não aceita JSON recebe
recusa de formato em vez da página de erro.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter professor com conteúdos cadastrados: a listagem é
  `Content.by_teacher_id(current_teacher.id)`, e um professor sem conteúdo devolveria lista
  vazia nos dois lados da comparação, que passaria sem provar nada. São necessários mais de 10
  conteúdos no perfil da sessão
- O CT-18 precisa de turma e disciplina correntes: sem elas a tela de novo registro redireciona
  para a tela inicial, e o campo de conteúdos não chega a ser renderizado

## Cenários

### Defeito

#### CT-15: o filtro de texto não derruba a listagem de conteúdos

- **Dado que** o usuário está autenticado com um professor que tem conteúdos cadastrados
- **Quando** abre `GET /contents.json?q=<termo>`
- **Então** a rota responde 200 com a mesma lista de conteúdos que devolve sem o parâmetro, sem
  página de exceção

Oráculo: o corpo JSON da resposta. Se o termo chegasse a `Content.search`, a rota responderia
500 com a página de exceção, então o status e o parse do JSON já separam os dois estados. A
comparação com a listagem sem `q` é o que prova que o termo foi ignorado, e não aplicado de
outro jeito: com o `limit(10)` aplicado a resposta viria com no máximo 10 registros, e a lista
sem filtro tem mais que isso.

**Detalhes Técnicos:**
- URL: `<baseURL>/contents.json` e `<baseURL>/contents.json?q=termo`
- Resposta: `page.goto(url)` devolve a resposta do documento; `status()` tem de ser 200
- Corpo: `JSON.parse(await resposta.text()).contents`, uma lista de `{ id, description }`
- Comparação: `id` dos dois lados em ordem numérica (a rota não ordena, e a ordem do banco não
  é contrato)
- Asserção extra: a lista sem filtro tem mais de 10 registros, senão o `limit(10)` não seria
  observável

#### CT-17: a listagem aberta no navegador responde 406 em vez da página de erro

- **Dado que** o usuário está autenticado
- **Quando** abre `GET /contents` no navegador, sem a extensão `.json`
- **Então** a navegação recebe 406 com corpo vazio, sem redirecionar para outra rota e sem a
  página de exceção

Oráculo: o status e o corpo da resposta da própria navegação. Um responder que aceite HTML
executa as consultas e estoura no template ausente: a resposta sai com status 500 e o corpo da
página de exceção ("Template is missing"). A recusa de formato chega antes do corpo da action e
devolve 406 sem corpo, e é o par status + corpo vazio que separa os dois estados.

**Detalhes Técnicos:**
- URL: `<baseURL>/contents`, sem extensão, com o `Accept` que o navegador manda
- Resposta: `page.goto(url)` devolve a resposta da navegação; `status()` tem de ser 406 (um
  responder que aceite HTML devolve 500 com a página de exceção)
- Corpo: `await resposta.text()` vazio - a recusa não renderiza nada
- A navegação é de documento (`response.request().isNavigationRequest()`), não um XHR

### Não regressão

#### CT-16: a busca textual continua filtrando os cadastros que a têm

- **Dado que** o usuário está autenticado
- **Quando** abre `GET /teachers.json?q=<nome de um professor>` e `GET /teachers.json?q=<termo
  sem correspondência>`
- **Então** o primeiro devolve só quem casa com o termo e o segundo devolve lista vazia

Oráculo: a lista de nomes do corpo JSON. O guarda de `apply_text_search` é um `respond_to?(:search)` sobre
a relation; se ele recusasse demais, a busca de professor deixaria de filtrar e o termo sem
correspondência passaria a devolver todos os professores. O termo sai do próprio dado
(o nome do primeiro professor da listagem sem filtro), então o cenário não depende de nome
fixo no arquivo.

**Detalhes Técnicos:**
- URL: `<baseURL>/teachers.json`, `?q=<nome completo do primeiro professor>` e
  `?q=zzzznaoexiste`
- Resposta: lista de `{ id, name, api_code, value }`
- Asserções: `q=<nome completo>` devolve aquele professor, só nomes que contêm o termo e menos
  registros que a listagem sem filtro; `q=zzzznaoexiste` devolve `[]`
- Outro professor cujo nome contém o do alvo também casa, então o cenário não exige que o alvo
  volte sozinho
- `Teacher.search` casa `name ILIKE %termo%` ou `api_code = termo`, então um termo sem
  correspondência textual e não numérico é o que garante lista vazia

#### CT-18: o autocomplete de conteúdos continua recebendo as sugestões

- **Dado que** o usuário está autenticado com turma e disciplina correntes e conteúdos
  cadastrados
- **Quando** pede `/contents` sem extensão negociando JSON pelo `Accept`, como o jQuery do
  select2 faz, e digita 3 caracteres no campo "Adicionar Conteúdos" da tela de novo registro de
  conteúdo por disciplina
- **Então** a rota responde 200 com a lista e o campo mostra sugestões que vieram do servidor

Oráculo: o status e o corpo da consulta que o select2 dispara, e o texto da lista de sugestões
renderizada. A recusa de formato não pode ser feita pela extensão da URL - o select2 pede a
mesma URL sem extensão e negocia JSON pelo cabeçalho -, então este cenário guarda a alternativa
de correção que quebraria o autocomplete. Ele passa antes e depois da correção: não reproduz o
defeito, e existe para acusar a recusa que alcance o caminho do AJAX. Só a opção "(Novo)" é
criada no navegador; sugestão sem esse sufixo veio do servidor.

**Detalhes Técnicos:**
- URL da tela: `<baseURL>/registros-de-conteudos-por-disciplina/novo`
- Campo: `#s2id_discipline_content_record_content_record_attributes_contents_tags`, com o input
  em `input.select2-input`; o select2 só consulta a partir de 3 caracteres
- Consulta observada: `GET /conteudos?filter[page]=1&filter[per]=10&filter[by_description]=<termo>
  &merge_objectives_by_code=<termo>`, sem extensão, com `Accept` de JSON
- Sugestões: `#select2-drop li.select2-result-selectable`
- O termo sai do primeiro conteúdo da própria listagem (`/contents.json`), não é fixo no arquivo
- Esperas: `toBeVisible({ timeout: 15000 })` na primeira sugestão; `waitForResponse` da consulta
  com `by_description` na URL antes da asserção do status

### Fora de escopo

O que fica fora do roteiro é a resposta de um cliente que peça explicitamente outro formato
(`/contents.html`): a recusa é a mesma 406, e o app não tem chamador que a peça.

## Autovalidação do roteiro

- Critérios cobertos: 2 de 2 (a listagem de conteúdos responde quando recebe `q`, sem quebrar a
  busca textual dos cadastros que a têm; o pedido que não aceita JSON é recusado com 406, e o
  autocomplete continua atendido).
- Cenários com rastreio: 4 de 4. CT-15 exercita o primeiro critério; CT-16 protege o outro lado
  do mesmo guarda, que é o risco real dele (recusar `q` onde o `search` existe); CT-17 exercita o
  segundo critério; CT-18 guarda o caminho que a recusa não pode alcançar.
- Cenários não verificáveis: nenhum. As três telas respondem na base de demonstração.

| Achado | Decisão | Evidência |
|---|---|---|
| `GET /contents?q=` sem extensão devolvia 500 com ou sem `q` | Vira o CT-17, sem o `q`: o 500 não vinha do filtro, vinha da falta de template | `/contents` responde "Template is missing" para `contents/index` |
| `q=` vazio não chega ao bloco do filtro | Fora do roteiro: o `has_scope` pula valor em branco, então o cenário passaria com ou sem o guarda e não distinguiria nada | `has_scope` 0.7.2, `apply_scopes`: o bloco só roda com `value.present?` |
| Nenhuma tela envia `q` para `contents_path`, então não há caminho de tela que exponha o defeito | A superfície automatizada é a própria rota em JSON, que o navegador renderiza; é a requisição que o rastro do monitoramento mostra | `app/assets/javascripts/views/discipline_content_records/form.js:51-57` manda `fetch_for_discipline_records`, não `q` |
| Um professor sem conteúdo devolveria lista vazia nas duas comparações | O `CT` exige mais de 10 registros na listagem sem filtro | asserção `toBeGreaterThan(10)` do CT-15 |
| Hard-codar o nome de um professor da base de demonstração envelheceria o spec | O termo é lido do próprio corpo de `/teachers.json` | resposta de `/teachers.json` |
| A listagem de conteúdos não tem `ORDER BY` | A comparação usa os `id` ordenados, não a ordem de chegada | `app/controllers/contents_controller.rb:28` |
| O CT-18 passa com e sem a correção | Mantido como guarda de regressão do caminho AJAX, e declarado como tal: ele não reproduz o defeito, acusa a correção que recuse a URL sem extensão | `app/assets/javascripts/select2-content-tags.js:36-45` pede `contents_path` sem extensão |
| O CT-17 tem poder de falhar: com um responder que aceite HTML a resposta é 500, não 406 | Verificado na tela e no spec, com o responder de HTML de volta na árvore de trabalho | página "Template is missing" em `/contents`, status 500 no `page.goto` |
| `page.goto` na rota recusada não resolve como documento no CLI do navegador | No driver da suíte a navegação resolve com a resposta e o `status()` é 406, que é o que o spec lê; a tela do par é capturada à parte | spec do CT-17 rodando verde com a correção |
| O driver de requisição da suíte (`request`) não completa o pedido neste app e estoura o tempo do teste | O CT-18 usa o próprio navegador (`page.evaluate` com `fetch`) e a resposta que o select2 dispara, em vez do cliente HTTP do Playwright | tentativa com `request.get` travada até o teto de 60 s do teste |
