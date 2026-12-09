# Roteiro E2E: filtro escalar nas listagens e na busca

## Contexto

As listagens montam o filtro a partir de `params[:filter]`, que a tela sempre envia
como hash (`?filter[by_classroom_id]=1`). Uma URL escrita à mão com `filter` de outro tipo
(`?filter=abc`, `?filter[]=abc`, `?filter=`) chega como string, lista ou string vazia, e a
montagem do filtro quebra: fora de development o usuário volta para a tela inicial com um
fault no monitoramento, e em development aparece a página de exceção.

O contrato é explícito no ponto de entrada: qualquer `filter` (ou o parâmetro de busca das
telas que usam `search`) que não seja hash é tratado como ausência de filtro, e a listagem
abre exatamente como abriria sem filtro nenhum.
O formulário e o paginador continuam no caminho do hash, que é o caminho normal de uso.

Este roteiro cobre o critério de aceite da issue: com `?filter=abc` a listagem abre sem filtro,
em todas as listagens que leem o filtro como hash, e não só nas de diário.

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

### Planos, registros de conteúdo e PEI

Estas listagens leem as chaves do filtro direto do hash (`params[:filter].delete(:by_author)`,
`params[:filter][:by_classroom_id] ||=`), então o valor escalar levantava `TypeError` em todas
elas: em development, a página de exceção; fora dele, o redirect para a tela inicial.

#### CT-09: `filter` escalar abre as listagens de planos, registros de conteúdo e PEI

- **Dado que** o usuário está autenticado com turma corrente
- **Quando** acessa a URL de cada listagem com `?filter=abc`
- **Então** a listagem abre com a tabela e o rodapé de paginação da listagem sem filtro

Oráculo: resumo da listagem (`#page_entries_info` e `#resources-tbody`) das duas URL - a com
`?filter=abc` e a sem filtro - é idêntico; mais o título do documento e a URL preservada.
O resumo distingue "filtro descartado" de "filtro aplicado" e de "tela que só abriu" (a página
de exceção não tem nenhum dos dois elementos). Listagem sem registro no perfil também serve:
ela mostra `0 no total` nos dois acessos.

| Listagem | Caminho | Título |
|---|---|---|
| Registros de conteúdos por disciplina | `/registros-de-conteudos-por-disciplina` | Registros de conteúdos por disciplina |
| Planos de aula por disciplina | `/planos-de-aulas-por-disciplina` | Planos de aula por disciplina |
| Planos de ensino por disciplina | `/planos-de-ensino-por-disciplina` | Planos de ensino por disciplina |
| Registros de conteúdos por áreas de conhecimento | `/registros-de-conteudos-por-areas-de-conhecimento` | Registros de conteúdos por áreas de conhecimento |
| Planos de aula por áreas de conhecimento | `/planos-de-aula-por-areas-de-conhecimento` | Planos de aula por áreas de conhecimento |
| Planos de ensino por áreas de conhecimento | `/planos-de-ensino-por-areas-de-conhecimento` | Planos de ensino por áreas de conhecimento |
| Plano Educacional Individualizado | `/planos-educacionais-individualizados` | Plano Educacional Individualizado |

**Detalhes Técnicos:**
- URL: `<baseURL><caminho>?filter=abc`
- Seletores: `table#resources` (visível), `#page_entries_info` (rodapé), `#resources-tbody` (linhas)
- Espera: `toBeVisible({ timeout: 15000 })` em `table#resources`
- Asserção: URL com `\?filter=abc$`, `toHaveTitle(título)` e resumo igual ao da URL sem filtro

#### CT-10: `filter` escalar abre a listagem de objetivos de aprendizagem

- **Dado que** o usuário está autenticado
- **Quando** acessa `/objetivos-de-aprendizagem-e-habilidades?filter=abc`
- **Então** a listagem abre com os mesmos registros e o mesmo total da listagem sem filtro

Oráculo: resumo da listagem (`#page_entries_info` e `#resources-tbody`) idêntico entre a URL
com `?filter=abc` e a sem filtro, mais o total maior que a página de dez registros - o que
mostra que a consulta não ficou com o recorte da paginação. Esta listagem monta o formulário a
partir de `OpenStruct.new(params[:filter])`, que levantava `NoMethodError` com o valor escalar.

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter=abc`
- Seletores: `#page_entries_info`, `#resources-tbody`
- O perfil precisa ter mais objetivos que uma página de dez

### Busca escalar

#### CT-11: `search` e `filter` escalares abrem o acompanhamento pedagógico

- **Dado que** o usuário está autenticado
- **Quando** acessa `/acompanhamento-pedagogico?filter=abc&search=abc`
- **Então** o painel abre no período padrão do calendário letivo, com os gráficos

Oráculo: os campos `#search_start_date`, `#search_end_date` e o `#school_days` iguais aos da
tela aberta sem filtro nem busca, mais os gráficos `#frequency_chart` e `#content_record_chart`
visíveis. É a tela que lê `search` como hash; ela também lê `filter`, então o cenário manda os
dois escalares de uma vez.

**Detalhes Técnicos:**
- URL: `/acompanhamento-pedagogico?filter=abc&search=abc`
- Seletores: `#search_start_date`, `#search_end_date`, `#school_days`, `#frequency_chart`
- Espera: `toBeVisible({ timeout: 15000 })` no campo de data inicial

#### CT-12: `filter` escalar não derruba a busca de notas

- **Dado que** o usuário está autenticado
- **Quando** requisita `/diario-de-avaliacoes/busca.json?filter=abc`
- **Então** a rota responde 200 com as mesmas notas da requisição sem filtro

Oráculo: o corpo JSON da rota. A tela do diário de avaliações consome essa rota pelo
JavaScript, e não há tela para abrir com esse parâmetro: o status e a lista de `id` de
`daily_notes` são o que distingue o conserto do defeito (com o valor escalar, a rota levantava
`TypeError` e respondia 500).

**Detalhes Técnicos:**
- URL: `/diario-de-avaliacoes/busca.json` e `/diario-de-avaliacoes/busca.json?filter=abc`
- Coleta: `page.goto` da rota, status da resposta e `JSON.parse(await resposta.text())`
- Asserção: status 200 nas duas e lista de `daily_notes[].id` ordenada idêntica

## Autovalidação do roteiro

- Critérios cobertos: 1 de 1 (`?filter=abc` abre a listagem sem filtro, sem redirect nem exceção).
  O "sem 302 nem fault" fica coberto pelo redirect que a URL final descartaria e pela página de
  exceção que o `table#resources` descartaria; o fault no monitoramento em si não é observável
  pela tela e ficou fora da automação.
- Cenários com rastreio: 8 de 8 (CT-05, CT-06, CT-07, CT-09, CT-10, CT-11 e CT-12 rastreiam o
  critério nas listagens e na rota que lê o filtro; CT-08 protege a não regressão do caminho de
  filtro legítimo).
- Cenários não verificáveis: nenhum. As 11 listagens de diário, as 6 listagens de planos e
  registros, o PEI, o acompanhamento pedagógico e a busca de notas abriram no ambiente de
  demonstração do run, e cada um deles falhou com o conserto desfeito.

| Achado | Decisão | Evidência |
|---|---|---|
| A issue fala de 12 listagens e o roteiro cobre mais que isso: as 11 de diário, as 6 de planos e registros, o PEI, o acompanhamento pedagógico e a rota de busca de notas | Cada cenário cobre o seu grupo - CT-05 (diário), CT-09 (planos, registros e PEI), CT-10 (objetivos de aprendizagem), CT-11 (acompanhamento pedagógico) e CT-12 (busca de notas) | `app/controllers/observation_diary_records_controller.rb:183` e os pares |
| `require_current_classroom` também redireciona para a tela inicial e faria o CT-05 passar por motivo errado | O usuário da sessão tem turma corrente (a listagem abre sem filtro); o oráculo exige `table#resources` e não só a URL, então o redirect por falta de turma continuaria reprovando | `app/controllers/application_controller.rb:236-241` |
| Título do documento poderia não ser único entre listagens vizinhas | Cada CT abre uma listagem só, então não há colisão dentro de um teste | `document.title` conferido em cada uma das URL |
| A página carrega o conteúdo de forma assíncrona | Espera explícita em `table#resources`, sem `sleep` | Snapshot com "Carregando ..." antes do conteúdo |
| "sem fault no monitoramento" não é observável pela tela | Fora da automação, coberto pelos specs de controller | `spec/controllers/observation_diary_record_controller_spec.rb` |
| Só "a tabela apareceu" não prova que o filtro foi descartado: uma consulta com filtro aplicado também desenha a tabela | CT-09 e CT-10 comparam o resumo da consulta (`#page_entries_info` e `#resources-tbody`) entre a URL com `?filter=abc` e a sem filtro | `spec/e2e/filtro-escalar-listagens.spec.js`, `resumoDaListagem` |
| A busca de notas não tem tela: o parâmetro chega por uma rota que o JavaScript consome | O cenário compara o corpo JSON, seguindo o precedente da listagem de conteúdos | `spec/e2e/busca-textual-listagem-conteudos.spec.js` |
| Telas que o app não serve, montadas por extensão carregada em runtime, e que também leem o filtro como hash | Fora deste roteiro: o contrato é o mesmo, e a cobertura delas fica nos specs de controller do repositório que as define; aqui o E2E cobre as telas do app |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Ausência de fault no monitoramento | Não é observável pela tela; o spec de controller é a prova |
| Listagens que leem `params[:search]` como hash sem conferir (faltas, calendários, planos de ensino, unidades e as montadas por componente carregado em runtime) | Fora do escopo da issue, registradas como pendência de follow-up |
| Endpoints JSON que assumem `filter` como hash e são chamados pelo JavaScript | Fora do escopo, registrados como pendência de follow-up; a busca de notas é a exceção porque o conserto a alcançou |
| Filtro legítimo alterando o resultado na tela | Já coberto pelos specs de controller e pelos testes de JS do formulário de filtro |
