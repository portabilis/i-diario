# Roteiro E2E: busca filtrável das listagens (corrida entre respostas)

## Contexto

As listagens com formulário `form.filterable_search_form` atualizam a tabela sozinhas: o JavaScript
de `app/assets/javascripts/index.js` dispara um `$.get` com `dataType: 'script'` e a resposta
(um `index.js.erb` de cada tela) substitui o `#resources-tbody`.
O jQuery executa o script no conversor, na ordem de chegada das respostas, e não na ordem de disparo.
Quando dois filtros mudam em sequência rápida, a resposta da busca antiga pode chegar depois da nova e
redesenhar a tabela com o resultado de um filtro que não está mais na tela.

A correção guarda o `jqXHR` da última busca e aborta a anterior antes de deixar a nova valer.
Este roteiro verifica que a tabela termina no resultado da última busca escolhida, em duas listagens
diferentes, e que o caminho normal (busca única e paginação remota) continua funcionando.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`.
- Sessão autenticada em `spec/e2e/.auth/user.json`, com permissão de leitura nas telas
  "Objetivos de aprendizagem e habilidades" e "Unidades".
- A base precisa ter objetivos de aprendizagem que diferenciem a etapa "Educação infantil" da
  "Ensino fundamental" e pelo menos uma unidade cadastrada; sem isso os cenários de corrida são
  pulados com a razão declarada.

## Cenários

### Corrida entre respostas (o defeito)

#### CT-01: troca rápida de etapa na listagem de objetivos de aprendizagem e habilidades

- **Dado que** a listagem está aberta e o filtro de etapa está em branco
- **Quando** o filtro de etapa muda para "Educação infantil" e, antes de a resposta chegar, muda
  para "Ensino fundamental"
- **Então** a tabela termina com os objetivos de "Ensino fundamental", que é a última etapa escolhida

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades`
- Gatilho: `change` em `#filter_by_step` (input `select2`, valores de `app/enumerations/bncc_steps.rb`)
- Corrida forçada: a primeira busca é atrasada com `page.route` e a resposta é entregue por
  `route.fulfill` com o corpo real da primeira busca, capturado antes; a segunda passa direto
- Oráculo: o texto de `#resources-tbody` depois da corrida comparado com o texto que a busca por
  "Ensino fundamental" produz sozinha, medido antes com buscas serializadas
- Espera: `page.waitForResponse` da segunda busca, o fim do handler de `page.route` e
  `window.jQuery.active === 0`
- Assertion: `expect(tbody.innerText).toBe(expected)`; o corpo atrasado marca a página ao ser
  executado (`window.__staleSearchApplied`), e a marca precisa ficar ausente

#### CT-02: duas buscas por nome em sequência rápida na listagem de unidades

- **Dado que** a listagem de unidades está aberta
- **Quando** o formulário é enviado com um nome inexistente e, antes de a resposta chegar, é
  enviado de novo com o campo de nome em branco
- **Então** a tabela termina com a listagem completa, que é o resultado da última busca enviada

**Detalhes Técnicos:**
- URL: `/unidades`
- Gatilho: `submit` de `form.filterable_search_form`, com `#search_search_name` preenchido
- Escopo aplicado: `search_name` de `app/models/unity.rb:74`
- Corrida forçada: mesmo atraso na primeira busca, com o corpo real capturado antes
- Oráculo: o texto de `#resources-tbody` depois da corrida comparado com o texto da busca com o
  campo em branco, medido antes com buscas serializadas
- Assertion: `expect(tbody.innerText).toBe(expected)`

### Caminho normal (regressão)

#### CT-03: busca única continua filtrando a listagem

- **Dado que** a listagem de objetivos de aprendizagem e habilidades está aberta
- **Quando** o filtro de etapa muda uma única vez, sem outra busca em voo
- **Então** a tabela mostra só os objetivos daquela etapa e o total de registros cai

**Detalhes Técnicos:**
- Passo inicial: `page.goto('/objetivos-de-aprendizagem-e-habilidades')`, sem filtro
- Sem filtro: `#page_entries_info` mostra a primeira página (`Exibindo 1 à 10`) e o maior total dos três passos
- Com "Ensino fundamental": o total de `#page_entries_info` cai em relação ao passo sem filtro
- Com "Educação infantil": a primeira linha do `#resources-tbody` tem código iniciado por `EI`
- Assertion: primeira linha do `#resources-tbody` começa com `EF` em "Ensino fundamental" e com
  `EI` em "Educação infantil"

#### CT-04: busca depois de uma busca já concluída mantém o resultado da última

- **Dado que** a listagem está aberta
- **Quando** duas buscas são feitas em sequência, cada uma esperando a anterior terminar
- **Então** a tabela mostra o resultado da última busca

**Detalhes Técnicos:**
- Sequência: etapa "Ensino fundamental", espera a resposta e o `jQuery.active` voltar a zero;
  depois etapa "Educação infantil", mesma espera
- Assertion: o texto do `#resources-tbody` depois da segunda busca é igual ao texto medido para
  "Educação infantil" e diferente do medido para "Ensino fundamental"
- Cobre o caso de a busca já concluída não ser abortada pela seguinte

#### CT-05: paginação remota continua trocando a página e preserva o filtro

- **Dado que** a listagem está aberta
- **Quando** o link da página 2 do paginador remoto é clicado
- **Então** a tabela passa a mostrar os registros seguintes e o paginador marca a página 2

**Detalhes Técnicos:**
- Seletor: `#paginator .pagination a` com texto `2`, e `#paginator .pagination .active` depois
- URL do clique: `/objetivos-de-aprendizagem-e-habilidades?page=2&...`, pelo `$.getScript` de
  `app/assets/javascripts/index.js:63`
- Sem filtro: `#page_entries_info` passa a `Exibindo 11 à 20`, no mesmo total da listagem sem filtro
- Com o filtro "Ensino fundamental" aplicado antes do clique: `#page_entries_info` passa a
  `Exibindo 11 à 20`, no total do filtro, ou seja, o filtro segue no link do paginador
- Assertion: `#paginator .pagination .active` tem texto `2` e o `#resources-tbody` muda em relação
  à página 1

## Cobertura automatizada

| Cenário | Spec |
|---|---|
| CT-01 | `spec/e2e/filterable_search_form.spec.js` › Objetivos de aprendizagem e habilidades |
| CT-02 | `spec/e2e/filterable_search_form.spec.js` › Unidades |
| CT-03 | verificado na navegação, sem spec (coberto no nível de unidade por `spec/javascript/filterable_search_form.test.js`) |
| CT-04 | verificado na navegação, sem spec (coberto no nível de unidade por `spec/javascript/filterable_search_form.test.js`) |
| CT-05 | verificado na navegação, sem spec (o diff não toca a paginação) |

## Autovalidação do roteiro

Contadores: 5 cenários, 5 rastreando critério, 2 automatizados em Playwright, 3 verificados na
navegação, 0 não verificáveis.

Cobertura do pedido:

| Critério | Cenário |
|---|---|
| "mudar dois filtros em sequência rápida dispara duas buscas" | CT-01, CT-02 |
| "a tabela sempre reflete o último filtro escolhido" | CT-01, CT-02, CT-04 |
| "cobertura em pelo menos uma listagem além da do card" | CT-02 (Unidades, gatilho `submit`) |
| "o cancelamento da busca anterior não quebra a busca normal" | CT-03, CT-05 |

Tabela achado/decisão/evidência:

| Achado | Decisão | Evidência |
|---|---|---|
| O gatilho `keyup` (digitação, com debounce de 1000 ms) não aparece em CT próprio | Lacuna declarada: o cancelamento está no ponto único `filterableSearch`, e o debounce torna a corrida dependente de tempo de digitação. CT-02 cobre a mesma tela pelo `submit` | `app/assets/javascripts/index.js:68-73` (keyup com `doneTypingInterval`) e `:56` (submit), ambos entrando em `filterableSearch` |
| `CT` de paginação não rastreia o defeito | Mantido na seção de regressão: o diff não toca a paginação, mas a paginação usa o mesmo `$` do jQuery e o indicador de carga global, e a corrida conhecida (pendência do card) mora ali | `app/assets/javascripts/index.js:58-66` |
| A corrida não aparece na tela sem forçar a ordem de chegada | O atraso por `page.route` é o que torna o cenário determinístico; sem ele a rede local responde rápido demais para a inversão acontecer | execução manual da corrida em `/objetivos-de-aprendizagem-e-habilidades`: com a correção `matchesExpected: true`, sem a correção `matchesStale: true` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Corrida entre paginação e busca de filtro | Defeito conhecido e não corrigido neste card, registrado como pendência de follow-up |
| Múltiplas listagens além das duas | As duas cobrem os dois gatilhos que disparam busca remota na listagem (change e submit) |
