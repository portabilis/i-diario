# Roteiro E2E: filtro escalar nas listagens de diário

## Contexto

As listagens de diário montam o filtro a partir de `params[:filter]`, que a tela sempre envia
como hash (`?filter[by_classroom_id]=1`). Uma URL escrita à mão com `filter` de outro tipo
(`?filter=abc`, `?filter[]=abc`, `?filter=`) chega como string, lista ou string vazia, e a
montagem do filtro quebra: fora de development o usuário volta para a tela inicial com um
fault no monitoramento, e em development aparece a página de exceção.

O contrato passou a ser explícito no ponto de entrada: qualquer `filter` que não seja hash é
tratado como ausência de filtro, e a listagem abre exatamente como abriria sem filtro nenhum.
O formulário e o paginador continuam no caminho do hash, que é o caminho normal de uso.

Este roteiro cobre o critério de aceite da issue: com `?filter=abc` a listagem abre sem filtro.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa ter professor, turma e disciplina, senão a própria listagem
  redireciona para a tela inicial por falta de turma corrente, e o vermelho do roteiro deixa
  de ser do defeito

## Cenários

### Caso feliz

#### CT-05: `filter` escalar abre cada listagem como se não houvesse filtro

- **Dado que** o usuário está autenticado com professor, turma e disciplina
- **Quando** acessa a URL de uma listagem de diário com `?filter=abc`
- **Então** a listagem renderiza com a própria tabela de registros, sem redirecionar para a
  tela inicial e sem página de exceção

Oráculo: `table#resources` visível (a tabela de registros da listagem, que só existe na
listagem) e título do documento igual ao da listagem. A URL final tem de continuar com o
`filter` que foi pedido, o que descarta o redirect.

| Listagem | Caminho | Título |
|---|---|---|
| Diário de observações | `/diario-de-observacoes` | Diário de observações |
| Avaliações numéricas | `/avaliacoes` | Avaliações numéricas |
| Diário de avaliações | `/diario-de-avaliacoes` | Diário de avaliações |
| Diário de avaliações conceituais | `/diario-de-avaliacoes-conceituais` | Diário de avaliações conceituais |
| Diário de avaliações complementares | `/diario-de-avaliacoes-complementares` | Diário de avaliações complementares |
| Notas de transferência | `/notas-de-transferencia` | Notas de transferência |
| Dispensa de avaliações | `/dispensa-de-avaliacoes` | Dispensa de avaliações |
| Diário de recuperações finais | `/diario-de-recuperacoes-finais` | Diário de recuperações finais |
| Diário de recuperações de avaliações | `/diario-de-recuperacoes-de-avaliacoes` | Diário de recuperações de avaliações |
| Diário de recuperações de avaliações da menor nota | `/diario-de-recuperacoes-de-avaliacoes-da-menor-nota` | Diário de recuperações de avaliações da menor nota |
| Diário de recuperações de etapas | `/diario-de-recuperacoes-de-etapas` | Diário de recuperações de etapas |

**Detalhes Técnicos:**
- URL: `<baseURL><caminho>?filter=abc`
- Seletor de tela: `table#resources` (`toHaveValue` não se aplica; usar `toBeVisible`)
- Espera: `toBeVisible({ timeout: 15000 })` no `table#resources`
- Asserções: URL com `\?filter=abc$`, `toHaveTitle(título)`, `table#resources` visível
- Sem filtro: o rótulo da paginação continua `Exibindo <n> à <m> de <total> no total` da listagem

#### CT-06: `filter` em lista abre a listagem

- **Dado que** o usuário está autenticado
- **Quando** acessa `/avaliacoes?filter[]=abc`
- **Então** a listagem abre sem filtro, igual ao acesso sem `filter`

**Detalhes Técnicos:**
- URL: `/avaliacoes?filter[]=abc`
- `params[:filter]` chega como `Array`, que a normalização também descarta
- Asserção: conteúdo da `table#resources` idêntico ao de `/avaliacoes`

#### CT-07: `filter` vazio abre a listagem

- **Dado que** o usuário está autenticado
- **Quando** acessa `/avaliacoes?filter=`
- **Então** a listagem abre sem filtro, igual ao acesso sem `filter`

**Detalhes Técnicos:**
- URL: `/avaliacoes?filter=`
- `params[:filter]` chega como string vazia; sem a normalização, o `||= {}` não a substitui
  porque string vazia é truthy em Ruby
- Asserção: conteúdo da `table#resources` idêntico ao de `/avaliacoes`

### Não regressão

#### CT-08: o `filter` escalar não muda a listagem em relação a nenhum filtro

- **Dado que** o usuário está autenticado
- **Quando** compara a listagem aberta sem `filter` e a aberta com `?filter=abc`
- **Então** as duas mostram os mesmos registros, na mesma ordem, com o mesmo resumo de paginação

Oráculo: texto normalizado da `table#resources` (cabeçalho, linhas e rodapé de paginação) das
duas URL é idêntico. `/avaliacoes` tem cinco registros no perfil usado, então a comparação
distingue "sem filtro" de "filtro aplicado", que é o que o critério de aceite exige.

**Detalhes Técnicos:**
- URL comparadas: `/avaliacoes` e `/avaliacoes?filter=abc`
- Coleta: `(await page.locator('table#resources').innerText()).replace(/\s+/g, ' ').trim()`
- Asserção: igualdade exata entre os dois textos

## Autovalidação do roteiro

- Critérios cobertos: 1 de 1 (`?filter=abc` abre a listagem sem filtro, sem redirect nem exceção).
  O "sem 302 nem fault" fica coberto pelo redirect que a URL final descartaria e pela página de
  exceção que o `table#resources` descartaria; o fault no monitoramento em si não é observável
  pela tela e ficou fora da automação.
- Cenários com rastreio: 4 de 4 (CT-05, CT-06, CT-07 rastreiam o critério; CT-08 protege a
  não regressão do caminho de filtro legítimo).
- Cenários não verificáveis: nenhum. As 11 listagens abriram no ambiente de demonstração do
  run, com `table#resources` presente em todas.

| Achado | Decisão | Evidência |
|---|---|---|
| A issue fala de 12 listagens; em `main` existem 11, porque a 12ª (`learning_objectives_and_skills`) recebe o filtro numa PR ainda não mergeada | Cobertura pelas 11 de `main` | `app/controllers/observation_diary_records_controller.rb:183` e os pares; a pendência da 12ª está registrada em fase anterior |
| `require_current_classroom` também redireciona para a tela inicial e faria o CT-05 passar por motivo errado | O usuário da sessão tem turma corrente (a listagem abre sem filtro); o oráculo exige `table#resources` e não só a URL, então o redirect por falta de turma continuaria reprovando | `app/controllers/application_controller.rb:236-241` |
| Título do documento poderia não ser único entre listagens vizinhas | Cada CT abre uma listagem só, então não há colisão dentro de um teste | `document.title` conferido em cada uma das 11 URL |
| A página carrega o conteúdo de forma assíncrona | Espera explícita em `table#resources`, sem `sleep` | Snapshot com "Carregando ..." antes do conteúdo |
| "sem fault no monitoramento" não é observável pela tela | Fora da automação, coberto pelos specs de controller | `spec/controllers/observation_diary_record_controller_spec.rb` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Ausência de fault no monitoramento | Não é observável pela tela; o spec de controller é a prova |
| As 7 listagens que ainda usam `params[:filter] ||= {}` sem montar o filtro | Fora do escopo da issue, registradas como pendência de follow-up |
| A 12ª listagem (objetivos de aprendizagem) | Depende de PR não mergeada |
| Filtro legítimo alterando o resultado na tela | Já coberto pelos specs de controller e pelos testes de JS do formulário de filtro |
