# Roteiro E2E: filtro da listagem de Objetivos de Aprendizagem e Habilidades

## Contexto

A listagem de Objetivos de Aprendizagem e Habilidades tem um formulário de filtro com quatro campos: Código, Descrição, Etapa e Série.

Quando a listagem é aberta com filtro na URL (link salvo, favorito ou link compartilhado), o servidor aplica o filtro e a lista vem correta, mas o formulário aparece vazio.
O efeito colateral é que qualquer busca seguinte parte com os campos em branco, e o filtro da URL é descartado em silêncio.

O defeito estava em duas peças:

- a view montava o formulário com `simple_form_for :filter` (símbolo), que não tem objeto de onde ler valor, então cada `f.input` saía sem `value`;
- o controller não montava o objeto de filtro a partir de `params[:filter]`, como as demais listagens do sistema já fazem.

A busca da listagem roda por AJAX: `app/assets/javascripts/index.js` serializa o formulário (`form.filterable_search_form`) e reenvia os campos preenchidos.
É por isso que a prova do conserto não é o HTML sozinho: o que distingue o comportamento consertado é a requisição da busca seguinte carregar os filtros da URL, em vez de carregá-los em branco.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run
- Sessão autenticada no `storageState` do projeto (`spec/e2e/.auth/user.json`)
- Base com objetivos de aprendizagem sincronizados (a listagem sem filtro tem mais de dez páginas na base do run)
- Nenhuma massa de teste é criada: os cenários leem o que já existe

## Cenários

### Feliz

#### CT-01: filtros da URL aparecem no formulário e a lista vem filtrada

- **Dado que** existe um link para a listagem com Etapa e Código na query string
- **Quando** o usuário abre esse link
- **Então** o campo Código aparece preenchido com o valor da URL, o campo Etapa aparece selecionado e a lista mostra apenas os registros que casam com os dois filtros

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter[by_step]=elementary_school&filter[by_code]=EF01`
- Seletores: `#filter_by_code`, `#filter_by_step` (input hidden do `Select2Input`), `#resources tbody tr td:first-child`
- Assertion: `await expect(page.locator('#filter_by_code')).toHaveValue('EF01')` e todo código de linha casando `^EF01`
- Observado na base do run: 90 registros, página de 10

#### CT-02: Etapa e Série escolhidas aparecem dentro do select2

- **Dado que** a URL traz Etapa e Série
- **Quando** o usuário abre a listagem e o Select2 monta os dois campos
- **Então** cada select2 exibe o rótulo do valor escolhido, e não o placeholder

O input hidden com o valor não prova que o usuário vê o filtro: quem desenha o item escolhido é o Select2, no cliente.

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter[by_step]=elementary_school&filter[by_grade]=first_year`
- Seletores: `#s2id_filter_by_step .select2-chosen` e `#s2id_filter_by_grade .select2-chosen`
- Assertions: texto `Ensino fundamental` e texto `1º ano`
- O rótulo vem de `BnccSteps` e das enumerações de série, não do value gravado no campo

### Validações

#### CT-03: nova busca mantém os filtros que vieram da URL

- **Dado que** o usuário abriu a listagem com Código e Etapa na URL
- **Quando** ele digita um termo no campo Descrição e a busca dispara
- **Então** a requisição da busca leva Código e Etapa junto com a Descrição, e o resultado continua restrito a eles

Este é o critério que o defeito quebrava: com os inputs vazios, a serialização mandava o filtro em branco e a lista voltava ao conjunto completo.
O oráculo primário é a query string da própria requisição, porque ela distingue o comportamento consertado do quebrado independentemente dos dados da base.

**Detalhes Técnicos:**
- URL inicial: `/objetivos-de-aprendizagem-e-habilidades?filter[by_step]=elementary_school&filter[by_code]=EF01`
- Ação: digitar `corpo` em `#filter_by_description` (a listagem busca a cada digitação, com 1s de pausa)
- Requisição observada: `GET /objetivos-de-aprendizagem-e-habilidades?...&filter[by_code]=EF01&filter[by_description]=corpo&filter[by_step]=elementary_school&filter[by_grade]=`
- Assertions: `filter[by_code]=EF01` e `filter[by_step]=elementary_school` na query string da requisição; total filtrado menor que o mesmo termo sem o filtro de código; todo código de linha casando `^EF01`
- Observado na base do run: `corpo` sozinho devolve 61 registros; com Código e Etapa, 3

### Bordas

#### CT-04: sem filtro na URL o formulário abre vazio

- **Dado que** o usuário abre a listagem sem query string
- **Quando** a tela carrega
- **Então** os quatro campos ficam vazios, os select2 mostram o placeholder e a lista traz o conjunto completo

Guarda o caminho de `params[:filter]` ausente, que é o que o objeto de filtro montado no controller precisa tolerar.

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades`
- Assertions: `#filter_by_code`, `#filter_by_description`, `#filter_by_step` e `#filter_by_grade` com valor vazio; `#s2id_filter_by_step .select2-chosen` com `Filtrar etapa`
- Observado na base do run: 1515 registros

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Chegada pelo link do menu lateral | O item vive num submenu recolhido do `#left-panel`, e o caminho não tem comportamento próprio: cai no mesmo `index` sem query string do CT-04 |
| Paginação de lista filtrada | O link do paginador já nasce com `filter[...]` no `href` e não passa pelo formulário; o defeito não estava ali |
| Percurso do select2 com clique na lista de opções | Exercita o componente e não o filtro que veio da URL; a leitura do valor aplicado é o CT-02 |

## Autovalidação do roteiro

### Cobertura

| Critério | CT |
| --- | --- |
| Filtro da URL reexibido nos campos do formulário | CT-01, CT-04 |
| Filtro da URL reexibido no select2 (JS do campo) | CT-02 |
| Busca seguinte preserva o filtro da URL | CT-03 |
| Listagem continua filtrada pelo que veio na URL | CT-01, CT-03 |
| Tela sem filtro não quebra | CT-04 |

### Aderência

| CT | Rastreia até |
| --- | --- |
| CT-01 | Filtro da URL reexibido nos campos e lista filtrada |
| CT-02 | Etapa e Série visíveis dentro do select2 |
| CT-03 | Busca seguinte preserva o filtro da URL |
| CT-04 | Tela sem filtro não quebra |

Nenhum CT ficou sem critério. O quinto cenário previsto, de chegada pelo menu, saiu da autovalidação por não rastrear critério próprio (ver Fora de escopo).

### Navegabilidade

| CT | Tela | Passo inicial |
| --- | --- | --- |
| CT-01 | Listagem de objetivos | `page.goto(url com filtro)` |
| CT-02 | Listagem de objetivos | `page.goto(url com filtro)` |
| CT-03 | Listagem de objetivos | `page.goto(url com filtro)` |
| CT-04 | Listagem de objetivos | `page.goto(rota sem query string)` |

Todas as telas foram confirmadas em navegação real antes de virar spec.

### Achados e decisões

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O formulário posta para a rota amigável `/objetivos-de-aprendizagem-e-habilidades`, não para `/learning_objectives_and_skills` | O roteiro e o spec usam a rota amigável, que é a do menu e a do `action` do formulário | `action` do `form.filterable_search_form` em tela |
| A busca é AJAX e não muda a URL da página | O CT-03 observa a requisição e o texto do paginador, não a URL | requisição `GET /objetivos-de-aprendizagem-e-habilidades?...&filter[by_description]=corpo` |
| Todas as linhas de resultado são códigos `EF01` na base do run | O CT-03 usa o código no começo de cada linha como oráculo secundário, além da query string | linhas renderizadas após a busca |
| `filter[by_grade]` é o outro campo select2 da tela e tem o mesmo caminho do defeito | Entrou no CT-02 junto com a Etapa | `#s2id_filter_by_grade .select2-chosen` exibindo `1º ano` |
