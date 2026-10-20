# Roteiro E2E: filtro de texto `q` na listagem de conteúdos

## Contexto

O `ApplicationController` declara o filtro `q` para toda listagem que chama `apply_scopes`, e o
bloco do filtro chamava `scope.search(value)` em qualquer model. Só `Student` e `Teacher` definem
`search`; nos demais o termo estourava `NoMethodError`, que o `rescue_from Exception` convertia
em 500.

`GET /contents` monta a listagem sobre `Content`, que não tem `search`, então a rota devolvia a
página de exceção em vez dos conteúdos do professor. O contrato agora é o mesmo que o filtro
`filter[...]` já segue: o termo que o cadastro não sabe aplicar é ignorado, o escopo volta
intacto (sem o `limit(10)`) e a listagem responde como responderia sem filtro nenhum.

Nenhuma tela envia `q` para `/contents`: as telas de registro de conteúdo e de plano de aula
mandam `filter[...]`, `merge_objectives_by_code` ou `fetch_for_discipline_records`. A superfície
observável do defeito é a própria rota, que é o que o rastro do monitoramento mostra - uma
requisição direta atendida por `contents#index`.

Este roteiro cobre o critério de aceite da issue: com `q` a listagem de conteúdos responde, e a
busca textual continua valendo nos cadastros que a têm.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter professor com conteúdos cadastrados: a listagem é
  `Content.by_teacher_id(current_teacher.id)`, e um professor sem conteúdo devolveria lista
  vazia nos dois lados da comparação, que passaria sem provar nada. Na base do run são 90
  registros no perfil da sessão

## Cenários

### Defeito

#### CT-15: o filtro de texto não derruba a listagem de conteúdos

- **Dado que** o usuário está autenticado com um professor que tem conteúdos cadastrados
- **Quando** abre `GET /contents.json?q=<termo>`
- **Então** a rota responde 200 com a mesma lista de conteúdos que devolve sem o parâmetro, sem
  página de exceção

Oráculo: o corpo JSON da resposta. Sem o conserto a rota responde 500 com a página de exceção
("undefined method `search'"), então o status e o parse do JSON já separam os dois estados. A
comparação com a listagem sem `q` é o que prova que o termo foi ignorado, e não aplicado de
outro jeito: com o `limit(10)` do bloco antigo a resposta viria com 10 registros, e a lista do
perfil tem 90.

**Detalhes Técnicos:**
- URL: `<baseURL>/contents.json` e `<baseURL>/contents.json?q=termo`
- Resposta: `page.goto(url)` devolve a resposta do documento; `status()` tem de ser 200
- Corpo: `JSON.parse(await resposta.text()).contents`, uma lista de `{ id, description }`
- Comparação: `id` dos dois lados em ordem numérica (a rota não ordena, e a ordem do banco não
  é contrato)
- Asserção extra: a lista sem filtro tem mais de 10 registros, senão o `limit(10)` não seria
  observável

### Não regressão

#### CT-16: a busca textual continua filtrando os cadastros que a têm

- **Dado que** o usuário está autenticado
- **Quando** abre `GET /teachers.json?q=<nome de um professor>` e `GET /teachers.json?q=<termo
  sem correspondência>`
- **Então** o primeiro devolve só quem casa com o termo e o segundo devolve lista vazia

Oráculo: a lista de nomes do corpo JSON. O guarda do conserto é um `respond_to?(:search)` sobre
a relation; se ele recusasse demais, a busca de professor deixaria de filtrar e o termo sem
correspondência passaria a devolver os 25 professores da base. O termo sai do próprio dado
(o nome do primeiro professor da listagem sem filtro), então o cenário não depende de nome
fixo no arquivo.

**Detalhes Técnicos:**
- URL: `<baseURL>/teachers.json`, `?q=<nome completo do primeiro professor>` e
  `?q=zzzznaoexiste`
- Resposta: lista de `{ id, name, api_code, value }`
- Asserções: `q=<nome completo>` devolve exatamente aquele professor e menos registros que a
  listagem sem filtro; `q=zzzznaoexiste` devolve `[]`
- `Teacher.search` casa `name ILIKE %termo%` ou `api_code = termo`, então um termo sem
  correspondência textual e não numérico é o que garante lista vazia

### Fora de escopo

`GET /contents?q=<termo>` sem a extensão `.json` responde 500 antes e depois do conserto, por
falta do template `contents/index`: a action declara `respond_to :json` e não tem view HTML.
Não é o defeito desta issue e não muda com ela, então nenhum `CT` usa o caminho sem extensão.

## Autovalidação do roteiro

- Critérios cobertos: 1 de 1 (a listagem de conteúdos responde quando recebe `q`, sem quebrar a
  busca textual dos cadastros que a têm).
- Cenários com rastreio: 2 de 2. CT-15 exercita o critério; CT-16 protege o outro lado do mesmo
  guarda, que é o risco real do conserto (recusar `q` onde o `search` existe).
- Cenários não verificáveis: nenhum. As duas rotas responderam no app do run.

| Achado | Decisão | Evidência |
|---|---|---|
| `GET /contents?q=` sem extensão devolve 500 antes e depois do conserto | Não entra como `CT`: o vermelho não viria do defeito. Registrado na seção "Fora de escopo" | `/contents` responde "Template is missing" para `contents/index` |
| `q=` vazio não chega ao bloco do filtro | Fora do roteiro: o `has_scope` pula valor em branco, então o cenário passaria antes e depois do conserto e não distinguiria nada | `has_scope` 0.7.2, `apply_scopes`: o bloco só roda com `value.present?` |
| Nenhuma tela envia `q` para `contents_path`, então não há caminho de tela que exponha o defeito | A superfície automatizada é a própria rota em JSON, que o navegador renderiza; é a requisição que o rastro do monitoramento mostra | `app/assets/javascripts/views/discipline_content_records/form.js:51-57` manda `fetch_for_discipline_records`, não `q` |
| Um professor sem conteúdo devolveria lista vazia nas duas comparações | O `CT` exige mais de 10 registros na listagem sem filtro, e a base do run tem 90 no perfil da sessão | contagem da listagem sem filtro no app do run |
| Hard-codar o nome de um professor da base de demonstração envelheceria o spec | O termo é lido do próprio corpo de `/teachers.json` | resposta de `/teachers.json` |
| A listagem de conteúdos não tem `ORDER BY` | A comparação usa os `id` ordenados, não a ordem de chegada | `app/controllers/contents_controller.rb:21` |
