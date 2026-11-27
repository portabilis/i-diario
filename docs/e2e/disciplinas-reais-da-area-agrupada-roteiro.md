# Roteiro E2E: disciplinas reais da área do conhecimento agrupada

## Contexto

Quando uma área do conhecimento agrupa descritores, o sincronizador do i-Educar grava as disciplinas da área
como descritoras e cria uma disciplina agrupadora, que só existe no i-Diário.
O perfil do professor dessa área aponta para a agrupadora, e as telas de nota numérica, de parecer por
disciplina e da cadeia de notas montam a lista de disciplinas do formulário com `.not_grouper`: a lista
traz as disciplinas reais, não pré-seleciona a agrupadora do perfil e rotula cada disciplina pela
`description` dela, que é o nome real.
O lançamento vai para a disciplina que o i-Educar recebe, que nunca é a agrupadora.
A agrupadora continua valendo como "a área inteira" nas listagens: o filtro padrão por ela lista o que foi
lançado nela e nas disciplinas reais da área, e o filtro por uma disciplina real lista só ela.

As telas cobertas são as nove com listagem e formulário da cadeia de notas, mais o parecer descritivo:

| Tela | Listagem | Formulário |
| --- | --- | --- |
| Avaliações numéricas | `/avaliacoes` | `/avaliacoes/novo` |
| Diário de avaliações | `/diario-de-avaliacoes` | `/diario-de-avaliacoes/novo` |
| Recuperação de avaliações | `/diario-de-recuperacoes-de-avaliacoes` | `/diario-de-recuperacoes-de-avaliacoes/novo` |
| Recuperação de menor nota | `/diario-de-recuperacoes-de-avaliacoes-da-menor-nota` | `/diario-de-recuperacoes-de-avaliacoes-da-menor-nota/novo` |
| Recuperação de etapa | `/diario-de-recuperacoes-de-etapas` | `/diario-de-recuperacoes-de-etapas/novo` |
| Recuperação final | `/diario-de-recuperacoes-finais` | `/diario-de-recuperacoes-finais/novo` |
| Avaliações complementares | `/diario-de-avaliacoes-complementares` | `/diario-de-avaliacoes-complementares/novo` |
| Dispensa de avaliações | `/dispensa-de-avaliacoes` | `/dispensa-de-avaliacoes/novo` |
| Notas de transferência | `/notas-de-transferencia` | `/notas-de-transferencia/novo` |
| Parecer descritivo por disciplina | consulta e edição de um lançamento | `/avaliacoes-descritivas/novo` |

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O perfil do usuário precisa ter turma e disciplina correntes; sem elas as telas redirecionam para a tela
  inicial
- **A base de demonstração não tem área do conhecimento agrupada**: `knowledge_areas` com
  `group_descriptors = true` são zero linhas e `disciplines` com `grouper = true` também, e a sessão do run é
  de administrador, cujo perfil está numa disciplina comum.
  É por isso que o comportamento que o card muda (a lista com as disciplinas reais no lugar da agrupadora)
  não tem como ser exercitado pela tela aqui: com esse dado, as dez telas renderizam exatamente o mesmo com
  o código da base e com o do card.
  O que a automação prende são as garantias que a mudança não pode quebrar, e a prova da correção em si é o
  spec de controller de cada tela, com registro real de agrupadora e de descritora.

## Cenários

### Caso feliz

#### CT-01: as listagens abrem com a disciplina do perfil no filtro

- **Dado que** o usuário está autenticado com turma e disciplina correntes
- **Quando** acessa cada uma das nove listagens da cadeia de notas
- **Então** o filtro de disciplina oferece a opção em branco e a disciplina do perfil, abre escolhido nela e
  desenha o nome da disciplina

Oráculo: o `data-elements` que o servidor manda para o input escondido do filtro (a lista que o select2 usa
para montar as opções), o valor do próprio input e o rótulo de `#s2id_<id do input> .select2-chosen`.
A lista vem do `DisciplineDecorator` nas listagens, então uma lista vazia, um rótulo vazio ou um filtro
abrindo sem disciplina aparecem aqui.

**Detalhes Técnicos:**
- URLs: as nove da tabela de cima
- Seletores: `#page_entries_info` (visível, âncora da listagem), `#filter_by_discipline_id` em oito telas e
  `#filter_by_discipline` na dispensa (`data-elements` e `value`), `#s2id_<id> .select2-chosen`
- Espera: `toBeVisible({ timeout: 30000 })` em `#page_entries_info`
- Asserção: exatamente uma opção além da sentinela `empty`, com `text` não vazio; `value` igual ao id
  dela; rótulo do select2 igual ao `text`

#### CT-02: as telas de cadastro abrem com a disciplina do perfil

- **Dado que** o usuário está autenticado e a listagem de Avaliações mostra a disciplina do perfil
- **Quando** acessa cada um dos nove formulários da cadeia de notas
- **Então** o campo Disciplina carrega a mesma disciplina da listagem, com o nome dela no rótulo

Oráculo: o `data-elements` e o `value` do input escondido do campo de disciplina de cada formulário,
comparados com a opção do filtro da listagem de Avaliações.
O campo do administrador é o `Select2DisciplineInput`, que recebe `without_grouper: true` nestas telas, e o
nome da disciplina vem do decorator nas telas do professor.

**Detalhes Técnicos:**
- URLs: as nove de formulário da tabela de cima
- Seletores: `form.smart-form` (visível), `#avaliation_discipline_id`, `#daily_note_discipline_id`,
  `#avaliation_recovery_diary_record_recovery_diary_record_attributes_discipline_id`,
  `#avaliation_recovery_lowest_note_recovery_diary_record_attributes_discipline_id`,
  `#school_term_recovery_diary_record_recovery_diary_record_attributes_discipline_id`,
  `#final_recovery_diary_record_recovery_diary_record_attributes_discipline_id`,
  `#complementary_exam_discipline_id`, `#avaliation_exemption_discipline_id`, `#transfer_note_discipline_id`
- Espera: `toBeVisible({ timeout: 30000 })` em `form.smart-form`
- Asserção: a opção com o id da disciplina do perfil está na lista, com o mesmo `text`; `value` igual ao id;
  rótulo do select2 igual ao `text`

#### CT-03: a coluna Disciplina das listagens mostra o nome da disciplina

- **Dado que** a turma do perfil tem avaliação numérica lançada
- **Quando** acessa a listagem de Avaliações numéricas e a do Diário de avaliações
- **Então** toda linha mostra, na coluna Disciplina, o mesmo nome que o filtro exibe

Oráculo: as células da coluna Disciplina de `#resources-tbody`, comparadas com o `text` da opção do filtro.
A coluna imprime `discipline&.description`, porque `discipline` devolve o nome da área para toda
disciplina de área agrupada.
As demais sete listagens abrem vazias para o perfil da base, e nelas não há linha para conferir.

**Detalhes Técnicos:**
- URLs: `/avaliacoes` e `/diario-de-avaliacoes`
- Seletores: `table#resources` (o índice da coluna sai do último `tr` de `thead`, pelo texto `Disciplina`),
  `#resources-tbody tr`
- Espera: `#page_entries_info` visível
- Asserção: a coluna existe, a listagem tem ao menos uma linha e o conjunto de disciplinas das células é
  exatamente o nome do filtro

#### CT-04: a consulta e a edição do parecer descritivo mostram o nome da disciplina

- **Dado que** existe parecer descritivo por disciplina lançado na base
- **Quando** acessa a consulta e a edição desse lançamento
- **Então** a coluna Disciplina mostra o nome da disciplina, e não em branco

Oráculo: a célula da coluna Disciplina do cabeçalho do parecer (`Escola`, `Turma`, `Disciplina`), em
`show.html.erb` e em `edit.html.erb`, que passaram a imprimir `discipline.description`.

**Detalhes Técnicos:**
- URLs: `/avaliacoes-descritivas/44` e `/avaliacoes-descritivas/44/editar`, o parecer da 5º Ano 1 - M em
  Ciências da base demo
- Seletores: a primeira `table` da página, a linha de valores depois do cabeçalho
- Asserção: a célula não está vazia

#### CT-09: a edição de um lançamento abre o campo com a disciplina do registro

- **Dado que** existe avaliação numérica lançada na turma e na disciplina do perfil
- **Quando** acessa a listagem de Avaliações numéricas e abre a edição da primeira linha
- **Então** o campo Disciplina fica travado na disciplina do lançamento, com o nome dela no rótulo, e a
  lista de opções tem só ela

Oráculo: o `data-elements` e o `value` do campo `#avaliation_discipline_id` na edição, comparados com a
célula da coluna Disciplina da linha de onde se partiu, mais o rótulo de `#s2id_<id> .select2-chosen` e o
atributo `readonly` do campo.
A lista da edição vem da disciplina do próprio lançamento, pelo caminho do registro salvo do
`Select2DisciplineInput`, que rotula pela `description` da disciplina.

**Detalhes Técnicos:**
- URL: a edição linkada em cada linha de `/avaliacoes`
- Seletores: `a.btn-success` dentro de `#resources-tbody tr`, `form.smart-form`, `#avaliation_discipline_id`
- Espera: `toBeVisible({ timeout: 30000 })` em `form.smart-form`
- Asserção: exatamente uma opção além da sentinela, com `text` igual à célula da coluna Disciplina da
  listagem; `value` igual ao id da opção; rótulo do select2 igual ao `text`; `readonly` presente

### Área do conhecimento agrupada (não verificável nesta base)

#### CT-05: o professor na agrupadora abre o formulário sem disciplina escolhida e com as reais da área

- **Dado que** o perfil do professor está na agrupadora de uma área que agrupa descritores
- **E que** ele tem vínculo na turma com a agrupadora e com disciplinas reais da mesma área
- **Quando** abre a nova avaliação numérica
- **Então** o campo Disciplina vem vazio e lista as disciplinas reais da área pelo nome, sem a agrupadora

Oráculo: o `data-elements` e o `value` de `#avaliation_discipline_id`, mais o mesmo par nas outras oito
telas de cadastro.

**Não verificável nesta base:** depende de uma área com `group_descriptors` e de um perfil na agrupadora,
que a base de demonstração não tem, e a sessão do run é de administrador.
O cenário fica em `test.fixme` no spec, e a prova é o spec de controller de cada tela, com registro real de
agrupadora e de descritora.

#### CT-06: o filtro padrão pela agrupadora lista a área inteira

- **Dado que** o perfil está na agrupadora e a turma tem lançamento gravado na agrupadora e numa disciplina
  real da mesma área
- **Quando** acessa a listagem de Avaliações numéricas sem trocar o filtro
- **Então** a listagem traz as duas linhas, e o filtro continua na agrupadora

Oráculo: as células da coluna Disciplina de `#resources-tbody`, com mais de um nome, e o `value` do filtro.

**Não verificável nesta base:** o mesmo dado do CT-05.
O cenário fica em `test.fixme` no spec.

#### CT-07: o administrador na agrupadora escolhe a disciplina real no formulário

- **Dado que** o perfil do administrador está na agrupadora de uma área que agrupa descritores
- **Quando** abre a nova avaliação numérica
- **Então** o campo Disciplina deixa de ser travado e oferece as disciplinas reais em que o professor do
  perfil tem vínculo na turma

**Não verificável nesta base:** o perfil da sessão está numa disciplina comum, então o campo continua
travado nela; sem área agrupada, o ramo novo do `Select2DisciplineInput` não é alcançado.
A prova é `spec/inputs/select2_discipline_input_spec.rb`.

#### CT-08: o formulário do parecer descritivo abre com as disciplinas reais

- **Dado que** o usuário está autenticado numa turma cuja regra de avaliação permite avaliação descritiva
- **Quando** acessa `/avaliacoes-descritivas/novo`
- **Então** a tela do formulário abre com o campo Disciplina

**Não verificável nesta base:** a turma do perfil da sessão não tem regra de avaliação que permita
lançamento descritivo, e a tela devolve para o início com o aviso "A regra de avaliação da turma informada
não permite lançamento de avaliações descritivas".
A consulta e a edição do parecer, que usam a mesma estrutura de disciplina, ficam no CT-04.

## Autovalidação do roteiro

- Critérios cobertos: 4 de 4 (a lista das telas de nota numérica com as disciplinas reais, a do parecer por
  disciplina, o filtro padrão pela agrupadora listando a área inteira, e nada mudando fora de área agrupada).
- Critérios com cenário automatizado na base do run: 1 de 4 (o "nada muda fora de área agrupada", nos
  CT-01 a CT-04 e no CT-09).
- Critérios sem cenário executável aqui: 3 de 4 (os CT-05, CT-06 e CT-07 dependem de uma área agrupada e de
  um perfil na agrupadora, e o CT-08 de uma regra de avaliação que a base não tem).
- Cenários não verificáveis na base do run: 4 de 9 (CT-05, CT-06, CT-07 e CT-08).

| Achado | Decisão | Evidência |
|---|---|---|
| A base de demonstração não tem área do conhecimento com descritores agrupados nem disciplina agrupadora | O comportamento que o card muda não tem como ser exercitado pela tela: CT-05 a CT-07 ficam em `test.fixme`, para quando a base tiver esse dado | `select count(*) from knowledge_areas where group_descriptors` e `select count(*) from disciplines where grouper` iguais a zero no banco do tenant do run |
| O perfil da sessão é de administrador numa disciplina comum, e a lista do campo de disciplina dele continua travada nela | O ramo novo do formulário (as disciplinas reais da área agrupada) não é alcançado pela tela; o CT-02 prende o que a mudança não pode quebrar no caminho comum | `users.current_discipline_id = 6` e `disciplines.grouper = false` na base do run |
| Sem o conserto, as dez telas e a edição de um lançamento de Avaliações renderizam exatamente o mesmo que com ele nesta base | Os CT-01 a CT-04 e o CT-09 são guarda de não regressão, e não prova da correção: as capturas antes e depois, com o código da base e com o do card, saem idênticas pixel a pixel | 20 telas capturadas nos dois lados e comparadas com `compare -metric AE`, zero pixels de diferença em todas |
| A turma do perfil não tem regra de avaliação que permita lançamento descritivo | O formulário do parecer (CT-08) não abre para esta sessão, e o par da tela sai pela consulta e pela edição de um lançamento existente (CT-04) | `/avaliacoes-descritivas/novo` redireciona para `/` com o aviso da regra de avaliação |
| A consulta e a edição do parecer dependem de um lançamento de outra turma | O CT-04 usa `/avaliacoes-descritivas/44`, o parecer da 5º Ano 1 - M em Ciências da base demo, como em `spec/e2e/historico-avaliacao-descritiva.spec.js` | id 44 na base do run |
| Duas listagens da cadeia têm lançamento na turma do perfil, e sete abrem vazias | O CT-03 compara as linhas só nas duas com lançamento; nas demais o CT-01 confere o filtro, que é o que a tela mostra | `#page_entries_info` com 5 e 4 registros nas duas primeiras e zero nas outras sete |
| Só a listagem de Avaliações numéricas tem lançamento com tela de edição | O CT-09 abre a edição pela primeira linha dessa listagem; as outras telas da cadeia não têm lançamento na turma do perfil para editar, e nelas a edição não é navegada | `#resources-tbody tr a.btn-success` presente em `/avaliacoes` e ausente nas outras sete listagens |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Sugerir a disciplina real na tela de parecer descritivo a partir do perfil | A issue limita a mudança à lista de disciplinas; a sugestão do perfil fica para o card que acompanha o tema das demais telas |
| Frequência, conteúdos, planos de aula e relatórios com a agrupadora | Continuam listando a agrupadora, como a issue define; o escopo é a nota e o parecer por disciplina |
| Lançamento antigo gravado na agrupadora deixa de ser alcançado pelo formulário | Não há migração de dado; os lançamentos continuam listados e editáveis onde a tela tem listagem |
