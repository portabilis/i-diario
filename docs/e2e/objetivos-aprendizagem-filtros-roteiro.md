# Roteiro E2E: filtros de Componente Curricular e Campo de Experiência

## Contexto

A listagem administrativa de Objetivos de Aprendizagem e Habilidades
(`/objetivos-de-aprendizagem-e-habilidades`, rota interna `/learning_objectives_and_skills`)
tem, no cabeçalho da tabela, um filtro de componente curricular e um de campo de experiência,
com opções vindas das enumerações `BnccDisciplines` (componente curricular, usado no Ensino
Fundamental e na EJA) e `BnccExperienceFields` (campo de experiência, usado na Educação
Infantil), e uma coluna que mostra o valor traduzido de cada registro.

Os dois filtros são exclusivos por etapa: o JS da listagem
(`app/assets/javascripts/views/learning_objectives_and_skills/index.js`) mostra só o filtro
compatível com a Etapa selecionada e descarta o valor do filtro incompatível no
`select2-selecting`, antes de o formulário ser serializado e a busca remota sair.

O que prova o comportamento é o corpo renderizado da tabela (`#resources-tbody`), o texto do
paginador (`#page_entries_info`) e os parâmetros da requisição que a interação dispara. O
cabeçalho com os filtros não é re-renderizado pela busca remota: o `index.js.erb` troca só o
`tbody` e o paginador.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`
- Sessão autenticada em `spec/e2e/.auth/user.json` (o projeto `setup` do Playwright a renova;
  o roteiro não refaz login à mão)
- Base com objetivos das três etapas e com o valor `computing` presente em **Componente
  curricular** e em **Campo de Experiência** - é o caso que prova que os filtros não se
  misturam (dados da base demo)

## Cenários

### Feliz

#### CT-01: exibição dos filtros e da coluna nova
- **Dado que** o usuário abre a listagem sem nenhum filtro aplicado
- **Quando** observa a linha de filtros e a linha de títulos da tabela
- **Então** vê os dois filtros (`Filtrar componente curricular` e `Filtrar campo de
  experiência`), a coluna "Componente curricular / Campo de experiência" e, em cada linha da
  página, o valor traduzido preenchido

#### CT-02: filtrar por Componente Curricular = Computação
- **Dado que** a listagem está aberta
- **Quando** seleciona `Computação` no filtro de componente curricular
- **Então** a requisição sai com `filter[by_discipline]=computing`, a lista mostra só
  objetivos do Ensino Fundamental/EJA (`EF..CO..`) e nenhuma linha da Educação Infantil

#### CT-03: filtrar por Campo de Experiência = Computação
- **Dado que** a listagem está aberta
- **Quando** seleciona `Computação` no filtro de campo de experiência
- **Então** a requisição sai com `filter[by_field_of_experience]=computing` e a lista mostra
  só objetivos da Educação Infantil (`EI..CO..`)

### Validações e comportamento condicional

#### CT-04: trocar a Etapa para Educação Infantil limpa o Componente Curricular
- **Dado que** o filtro de Componente Curricular = `Computação` está aplicado
- **Quando** seleciona a Etapa `Educação infantil`
- **Então** a requisição sai com `filter[by_step]=child_school` e `filter[by_discipline]`
  vazio, o filtro de componente fica oculto com o valor limpo e a lista recarrega só com
  objetivos da Educação Infantil

#### CT-05: trocar a Etapa para Ensino Fundamental limpa o Campo de Experiência
- **Dado que** a Etapa `Educação infantil` e o Campo de Experiência = `Computação` estão
  aplicados
- **Quando** seleciona a Etapa `Ensino fundamental`
- **Então** a requisição sai com `filter[by_step]=elementary_school` e
  `filter[by_field_of_experience]` vazio, o filtro de campo fica oculto com o valor limpo e a
  lista recarrega só com objetivos do Ensino Fundamental

### Combinações e paginação

#### CT-06: filtros combinados mantêm a paginação remota
- **Dado que** Etapa = `Ensino fundamental`, Componente = `Computação` e Série = `1º ano`
  estão aplicados
- **Quando** clica na página `2` do paginador remoto
- **Então** a requisição de página leva os três filtros, o paginador passa a exibir
  `Exibindo 11 à 16 de 16 no total` e as linhas continuam restritas aos filtros aplicados

#### CT-07: filtro de Código combinado com o filtro novo
- **Dado que** o filtro de Componente Curricular = `Computação` está aplicado
- **Quando** digita `EF01CO03` no filtro de Código
- **Então** a listagem estreita para um único registro, ainda do componente `Computação`

### Borda

#### CT-08: estado vazio cobre a largura da tabela
- **Dado que** a listagem está aberta
- **Quando** digita no filtro de Código um valor sem nenhum registro
- **Então** a tabela mostra uma única linha com a mensagem "Nenhum registro encontrado", com
  `colspan` igual à quantidade de colunas do cabeçalho

### Cadastro e edição: campos exclusivos de cada etapa

O cadastro (`/objetivos-de-aprendizagem-e-habilidades/novo`) e a edição usam a mesma regra de
etapa da listagem: a Educação Infantil usa Campo de Experiência; o Ensino Fundamental e a EJA
usam Componente Curricular e Unidade Temática.
A regra vive em `app/assets/javascripts/views/learning_objectives_and_skills/bncc_step_fields.js`,
carregado pelas duas views antes do script da página; sem ele, o script da página para com
`ReferenceError` e nenhum campo de etapa aparece.
Todos os cenários deste grupo também reprovam se a página registrar qualquer erro de script.

#### CT-09: cadastro novo sem etapa
- **Dado que** o usuário abre o cadastro de um objetivo novo
- **Quando** nenhuma Etapa foi escolhida
- **Então** os blocos de Campo de Experiência, Componente Curricular e Unidade Temática ficam
  ocultos

#### CT-10: etapa Ensino Fundamental no cadastro
- **Dado que** o cadastro novo está aberto
- **Quando** escolhe a Etapa "Ensino fundamental"
- **Então** Componente Curricular e Unidade Temática aparecem, Campo de Experiência fica
  oculto e as séries da etapa são buscadas

#### CT-11: etapa Educação para Jovens e Adultos no cadastro
- **Dado que** o cadastro novo está aberto
- **Quando** escolhe a Etapa "Educação para jovens e adultos"
- **Então** aparecem os mesmos campos do Ensino Fundamental

#### CT-12: troca de etapa para Educação Infantil no cadastro
- **Dado que** o cadastro está com Etapa "Ensino fundamental", Componente "Computação" e uma
  Unidade Temática digitada
- **Quando** troca a Etapa para "Educação infantil"
- **Então** Campo de Experiência aparece, os campos do Ensino Fundamental somem e Componente
  Curricular e Unidade Temática ficam vazios

#### CT-13: troca de etapa para Ensino Fundamental no cadastro
- **Dado que** o cadastro está com Etapa "Educação infantil" e Campo de Experiência
  "Computação"
- **Quando** troca a Etapa para "Ensino fundamental"
- **Então** o Campo de Experiência fica oculto e vazio

#### CT-14: edição de objetivo da Educação Infantil
- **Dado que** existe o objetivo `EI03CO01`, da Educação Infantil, com campo "Computação"
- **Quando** o usuário o abre pela listagem
- **Então** a edição mostra o Campo de Experiência preenchido com `computing` e oculta os
  campos do Ensino Fundamental

## Detalhes Técnicos

### CT-01
- URL: `/objetivos-de-aprendizagem-e-habilidades`
- Seletores: `#s2id_filter_by_discipline`, `#s2id_filter_by_field_of_experience`,
  `.discipline-filter`, `.field-of-experience-filter`, `#resources-tbody tr td`
- Coluna nova: 5ª célula (índice 4) de cada linha
- Assertion: os dois containers visíveis, o `columnheader` "Componente curricular / Campo de
  experiência" visível e todas as células da coluna com valor não vazio

### CT-02
- Abertura do select2: clique em `#s2id_filter_by_discipline a.select2-choice`
- Busca do dropdown: `#select2-drop .select2-input`; opção: `#select2-drop .select2-results li`
- Requisição observada:
  `GET /objetivos-de-aprendizagem-e-habilidades?...&filter[by_discipline]=computing&...`
- Resultado observado na base demo: `Exibindo 1 à 10 de 104 no total`, primeira linha
  `EF01CO01`, todas as 10 linhas começando com `EF..CO`
- Assertion: parâmetro `filter[by_discipline]=computing`; códigos casando `^EF\d{2}CO`; Etapa
  diferente de "Educação infantil"

### CT-03
- Abertura do select2: `#s2id_filter_by_field_of_experience a.select2-choice`
- Requisição observada: `...&filter[by_field_of_experience]=computing&...`
- Resultado observado: `Exibindo 1 à 10 de 11 no total`, primeira linha `EI03CO01`
- Assertion: parâmetro `filter[by_field_of_experience]=computing`; todas as linhas com Etapa
  "Educação infantil" e coluna "Computação"

### CT-04
- Estado inicial: componente curricular = `Computação` (104 registros)
- Abertura do select2 de Etapa: `#s2id_filter_by_step a.select2-choice`; opção
  `Educação infantil`
- Requisição observada:
  `...&filter[by_step]=child_school&filter[by_grade]=&filter[by_discipline]=&filter[by_field_of_experience]=&...`
- Assertion: `filter[by_discipline]` vazio na requisição; `#filter_by_discipline` com valor
  vazio; `.discipline-filter` oculto; `.field-of-experience-filter` visível; primeira linha
  `EI01CG01`

### CT-05
- Estado inicial: Etapa `Educação infantil` + campo `Computação` (11 registros)
- Requisição observada: `...&filter[by_step]=elementary_school&...&filter[by_field_of_experience]=&...`
- Assertion: `filter[by_field_of_experience]` vazio na requisição;
  `#filter_by_field_of_experience` com valor vazio; `.field-of-experience-filter` oculto;
  `.discipline-filter` visível

### CT-06
- Paginador: `#paginator` com links de página gerados por `paginate(..., remote: true)`
- Requisição de página observada: `GET ...?page=2` com os três filtros no `query string`
- Resultado observado: `Exibindo 11 à 16 de 16 no total` na segunda página
- Assertion: `page=2` na requisição, os três filtros preservados, textos das linhas dentro do
  componente `Computação` e da série `1º ano`

### CT-07
- Campo de código: `#filter_by_code` (input de texto; dispara busca por `keyup` com debounce
  de 1s em `app/assets/javascripts/index.js`)
- Resultado observado: `Exibindo 1 à 1 de 1 no total`, linha `EF01CO03`
- Assertion: a listagem estreita para uma linha e a coluna continua `Computação`

### CT-08
- Campo de código: `#filter_by_code`; valor observado `ZZZZZZZZ` (nenhum código casa)
- Resultado observado: `Exibindo 0 à 0 de 0 no total` e uma linha com `colspan="6"`
- Assertion: a linha de vazio tem `colspan` igual à contagem de `th` da linha de títulos da
  tabela (6 na tabela atual)

### CT-09 a CT-14 (cadastro e edição)
- URL: `/objetivos-de-aprendizagem-e-habilidades/novo`; edição pelo link do código na
  listagem, depois de filtrar por `#filter_by_code` = `EI03CO01`
- Etapa: select2 `#s2id_learning_objectives_and_skill_step`, opções "Educação infantil",
  "Educação para jovens e adultos" e "Ensino fundamental"
- Blocos: `form .only-child-school` (Campo de Experiência) e `form .only-elementary-school`
  (Componente Curricular e Unidade Temática); o oráculo é o `display` calculado de cada bloco
  (`none` ou `block`)
- Campos limpos: `#learning_objectives_and_skill_discipline`,
  `#learning_objectives_and_skill_thematic_unit`,
  `#learning_objectives_and_skill_field_of_experience` (valor `''`)
- Espera: a troca de Etapa dispara `GET /objetivos-de-aprendizagem-e-habilidades/fetch_grades.json?step=<etapa>`;
  o spec espera essa resposta antes de conferir os blocos
- Erros de script: o spec coleta `pageerror` em cada cenário e exige a lista vazia
- Prova de que o spec pega a regressão: com a inclusão de `bncc_step_fields` removida das duas
  views, CT-04, CT-05 e CT-09 a CT-14 reprovaram com `BnccStepFields is not defined`; com a
  inclusão restaurada, os 14 cenários passaram

## Não verificado neste roteiro

| Item | Por quê |
|---|---|
| Endpoint `contents` (seleção de objetivos nos planos de aula/ensino) | Não é exercitado por esta tela; o `Index` da listagem não o consome. A garantia é que o diff não toca o endpoint nem a action `contents` |
| Comportamento com a Etapa vazia ao recarregar a URL com filtros no `query string` | Os inputs do formulário de filtro não são repreenchidos a partir da URL (comportamento da listagem inteira, igual para Código, Descrição, Etapa e Série); o roteiro cobre o fluxo interativo |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Escolher a linha em branco do select2 | Comportamento conhecido, a ser tratado em alteração própria: o valor `empty` é enviado como filtro e zera a listagem, o que já acontece em Etapa e Série |
| Dependente entre Série e Etapa | Declarado fora de escopo no próprio pedido |
| Filtro de Descrição | Combinação com o componente curricular coberta pelo spec de controller (`combines description and discipline`); nesta tela o caminho de texto é o mesmo do Código, exercitado no CT-07 |

## Autovalidação do roteiro

Cobertura e aderência:

| Critério de aceite | CT |
|---|---|
| Filtro de Componente Curricular e de Campo de Experiência com as opções das enumerações | CT-01 |
| Componente Curricular = "Computação" retorna só `discipline = computing` | CT-02 |
| Campo de Experiência retorna só o `field_of_experience` selecionado | CT-03 |
| Filtros novos combinados com os existentes e paginação remota funcionando | CT-06, CT-07 |
| Trocar a Etapa oculta/desabilita e limpa o filtro incompatível | CT-04, CT-05 |
| Coluna Componente/Campo mostra o valor traduzido de cada registro | CT-01 (e confirmado por CT-02, CT-03 e CT-06) |
| `colspan` da linha de vazio e do rodapé ajustado para a nova quantidade de colunas | CT-08 |
| Nada muda no endpoint `contents` | Sem CT: a tela coberta não o consome; trazido em "Não verificado neste roteiro" |

Achados e decisões:

| Achado | Decisão | Evidência |
|---|---|---|
| A linha em branco do select2 envia `empty` e zera a listagem | Fora de escopo, a ser tratado em alteração própria; nenhum CT automatiza o comportamento defeituoso | `app/controllers/application_controller.rb:44-51`, `app/assets/javascripts/select2.js:36-41` |
| URL com filtros no `query string` não repreenche os inputs do formulário | Não vira CT: comportamento da listagem inteira, igual para todos os filtros; registrado em "Não verificado" | `app/inputs/select2_input.rb`, `app/views/learning_objectives_and_skills/index.html.erb:7-8` |
| "Computação" existe nas duas enumerações | Vira CT, é justamente a prova de que os filtros não se misturam | CT-02 (só `EF..CO`) comparado com CT-03 (só `EI..CO`) |

Contadores: 8 cenários, 8 aderentes a um critério, 0 sem rastreio. Critérios com cobertura:
7 de 8 (o oitavo é declarado sem CT de tela).

### Regra de etapa compartilhada entre listagem e cadastro

| Critério de aceite | CT |
|---|---|
| A regra de etapa fica num único arquivo, incluído nas duas views | CT-04, CT-05 (listagem) e CT-09 a CT-14 (cadastro e edição): todos reprovam sem a inclusão |
| A listagem continua mostrando e limpando o filtro conforme a etapa | CT-04, CT-05 |
| O cadastro continua mostrando e limpando os campos conforme a etapa | CT-09 a CT-13 |
| A edição continua abrindo com o campo da etapa do registro | CT-14 |
| Nada muda para o usuário | CT-04, CT-05 e CT-09 a CT-14, verdes com o mesmo comportamento descrito |

| Achado | Decisão | Evidência |
|---|---|---|
| O cadastro não tinha cenário de tela, e é a view que mais depende da ordem de carga | Vira CT-09 a CT-14, com `pageerror` como oráculo extra | `app/views/learning_objectives_and_skills/_form.html.erb:1-4` |
| Ao abrir a edição, o script limpa o campo da etapa incompatível | Não vira CT próprio: o CT-14 confere que o campo da etapa do registro continua preenchido | `app/assets/javascripts/views/learning_objectives_and_skills/form.js:13-27` |

Contadores: 6 cenários novos, 6 aderentes a um critério, 0 sem rastreio, 0 não verificados.
Critérios com cobertura: 5 de 5.
