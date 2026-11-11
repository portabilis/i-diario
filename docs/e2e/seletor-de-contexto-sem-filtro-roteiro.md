# Roteiro E2E: seletor de contexto sem o parâmetro de filtro

## Contexto

As seis rotas JSON do seletor de contexto do cabeçalho (`/current_role/available_unities`, `available_classrooms`, `available_disciplines`, `available_school_years`, `available_teachers` e `available_teacher_profiles`) montam as opções dos campos Unidade, Ano Letivo, Turma, Professor, Disciplina e Perfil do professor.
Cada uma delas lê `params.dig(:filter).slice(...)`, e a tela envia o filtro como hash (`?filter[by_unity_id]=1`); a requisição sem o parâmetro fazia `params.dig(:filter)` devolver `nil` e a rota estourava com `undefined method 'slice' for nil:NilClass`.
Em desenvolvimento o estouro é a página de exceção, com status 500; em produção o `rescue_from Exception` do `ApplicationController` registra a exceção no monitoramento e redireciona para a raiz, então a resposta que chega ao cliente é a página inicial, não a lista.
O contrato passa a ser: requisição sem filtro é tratada como ausência de filtro, e a lista sai do contexto atual do usuário, o mesmo que a página monta ao abrir.
Em `available_teachers` há um segundo ponto: a lista vazia é decidida por `filters[:by_classroom_id].blank?`, que sem o `blank?` estoura com a chave ausente.

O oráculo é o corpo da resposta JSON, e não um elemento de página: a tela não tem página para essas rotas, o multiselect as consome e monta as opções.
O precedente é o CT-12 do roteiro do filtro escalar, que faz o mesmo com a busca de notas.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter unidade, ano letivo, turma e disciplina correntes: sem eles a página inicial não monta o seletor e o CT-04 não tem o que exercitar
- O CT-04 precisa de mais de uma escola entre as disponíveis para o usuário: ele troca a unidade corrente por outra

## Cenários

### Defeito e conserto

#### CT-01: as seis rotas respondem sem o parâmetro de filtro

- **Dado que** o usuário está autenticado com o contexto corrente preenchido
- **Quando** acessa a URL de cada uma das seis rotas sem nenhum `filter`
- **Então** a rota responde 200 com JSON e a chave da própria lista, e não a página de exceção do Rails

Oráculo: status 200, `content-type` de JSON e o corpo com exatamente a chave da rota (`unities`, `classrooms`, `disciplines`, `school_years`, `teachers`, `teacher_profiles`).
Sem o conserto, a resposta é a página de exceção do Rails, em HTML e com status 500, e o `JSON.parse` do corpo nem chega a acontecer.

| Rota | Chave | Lista com opções no contexto de demonstração |
|---|---|---|
| `available_unities` | `unities` | sim (as escolas do usuário) |
| `available_classrooms` | `classrooms` | sim |
| `available_disciplines` | `disciplines` | sim |
| `available_school_years` | `school_years` | sim |
| `available_teachers` | `teachers` | não: sem filtro não há turma, e a lista sai vazia |
| `available_teacher_profiles` | `teacher_profiles` | não: o usuário do perfil não é professor |

**Detalhes Técnicos:**
- URL: `<baseURL>/current_role/<acao>.json`, sem query string
- Coleta: `page.goto(url)`, status e `content-type` da resposta, e `resposta.json()`
- Asserção: status 200, `content-type` com `application/json`, corpo com a chave da rota e valor em lista
- `available_teachers` devolve exatamente `{"teachers":[]}`, que é o caminho do `filters[:by_classroom_id].blank?`
- `available_unities` devolve as mesmas escolas que `window.state.available_unities`, lidas da página inicial

#### CT-02: filtro escalar é tratado como ausência de filtro

- **Dado que** o usuário está autenticado
- **Quando** acessa `/current_role/available_unities.json?filter=abc`
- **Então** a rota responde 200 com a mesma lista da URL sem filtro

**Detalhes Técnicos:**
- URLs comparadas: `/current_role/available_unities.json` e `/current_role/available_unities.json?filter=abc`
- Asserção: corpos JSON iguais

### Não regressão

#### CT-03: a requisição que leva o filtro legítimo continua devolvendo o mesmo conteúdo

- **Dado que** o usuário está autenticado
- **Quando** acessa a rota com o `filter` que o próprio componente envia
- **Então** a resposta é 200 e o conteúdo é o mesmo de sem filtro

Oráculo: corpo JSON de `available_unities` com `filter[by_user_role_id]=<perfil corrente>` igual ao de sem filtro, e `available_school_years` com `filter[by_unity_id]` e `filter[by_user_role_id]` devolvendo os anos letivos da unidade.
O id do perfil e o da unidade saem de `window.state`, e não de um id fixo do banco de demonstração.

**Detalhes Técnicos:**
- URLs: `/current_role/available_unities.json?filter[by_user_role_id]=<id>` e `/current_role/available_school_years.json?filter[by_unity_id]=<id>&filter[by_user_role_id]=<id>`
- Asserção: igualdade do corpo no primeiro caso e lista de anos não vazia no segundo

#### CT-04: o seletor do cabeçalho continua buscando as listas ao trocar a unidade

- **Dado que** o usuário está na página inicial com o seletor de contexto fechado
- **Quando** abre o seletor em "Alterar perfil" e escolhe outra unidade
- **Então** o componente busca o ano letivo pela rota, com a unidade escolhida no filtro, e mostra essa unidade no campo

Oráculo: a resposta da requisição que o próprio componente dispara (`available_school_years`, 200, com a unidade escolhida em `filter[by_unity_id]` e os anos letivos no corpo) e o texto do campo Unidade.
Este cenário não confirma nada do formulário: nenhum "Alterar perfil" é submetido, então o contexto do usuário não é gravado.

**Detalhes Técnicos:**
- Seletores: `#user-info-selector` (abre o seletor), `#current-unity-container .multiselect` (abre a lista), `#current-unity-container .multiselect__option` (a opção, filtrada pelo nome), `#current-unity-container .multiselect__single` (a unidade escolhida)
- Unidade escolhida: a primeira da lista cujo id difere de `window.state.current_unity.id`; para administrador a lista vem em ordem alfabética, então a posição não separa a corrente das outras
- Espera: `page.waitForResponse` da rota `available_school_years`, disparado antes do clique na opção
- Asserção: status 200, `filter%5Bby_unity_id%5D=<id da unidade>` na URL da resposta, `school_years` não vazio e o campo com o nome da unidade

## Autovalidação do roteiro

- Critérios cobertos: 1 de 1 (a rota do seletor de contexto responde sem o parâmetro de filtro, com a lista do contexto atual).
  O "sem fault no monitoramento" não é observável pela tela e ficou no spec de controller `spec/controllers/current_role_controller_spec.rb`.
- Cenários com rastreio: 4 de 4 (CT-01 e CT-02 rastreiam o critério; CT-03 e CT-04 protegem o caminho legítimo do filtro e a superfície do seletor).
- Cenários não verificáveis: nenhum. As seis rotas responderam no ambiente de demonstração do run.
  Com o conserto desfeito, 10 dos 12 casos do spec ficam vermelhos; os 2 que passam sem ele são os de filtro legítimo, que é exatamente o que o CT-03 e o CT-04 conferem.

| Achado | Decisão | Evidência |
|---|---|---|
| A rota não tem página: só o multiselect a consome | O oráculo é o corpo da resposta, como no CT-12 do roteiro do filtro escalar | `spec/e2e/filtro-escalar-listagens.spec.js`, `corpoJson` |
| Sem o conserto, em desenvolvimento a resposta é a página de exceção do Rails: o status 500 sozinho já discrimina | O spec confere status e `content-type` antes de ler o JSON; o vermelho sai com a mensagem do status, e não com erro de parse | `seletor-contexto-unidades-antes.png` |
| O CT-01 cobriria a rota sem provar que ela devolve o contexto atual do usuário, e não uma lista qualquer | O caso de `available_unities` compara a lista com `window.state.available_unities` da própria página | `app/javascript/components/CurrentUnity.vue:38` |
| `available_teachers` não tem lista para conferir sem filtro | O caso confere a lista vazia, que é o caminho do `by_classroom_id.blank?` | `app/controllers/current_role_controller.rb:52-53` |
| Trocar a unidade no seletor poderia gravar o contexto do usuário | O cenário para antes do botão "Alterar perfil": a troca só dispara a busca, e o formulário não é submetido | `app/javascript/components/ProfileChanger.vue:39-42` |
| O usuário do perfil tem um único papel, então não há troca de perfil para exercitar | A superfície exercitada é a troca de unidade, que é a que dispara uma das rotas do seletor | `window.state.available_roles` com um único papel |
| A lista de anos letivos é a mesma nas duas unidades da demonstração, e o texto sozinho não provaria que a busca aconteceu | O cenário espera a resposta da requisição e confere a unidade no filtro dela | `waitForResponse` de `available_school_years` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Ausência de fault no monitoramento | Não é observável pela tela; o spec de controller é a prova |
| Troca de perfil no seletor | O usuário do perfil de demonstração tem um único papel, e o seletor não oferece outra opção |
| Filtro com valor escalar dentro de uma chave (`filter[by_unity_id][]=1`) | Não é o defeito desta issue, e a lista vazia que ele devolve não muda a rota |
