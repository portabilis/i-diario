# Roteiro E2E: área de conhecimento agrupada no Diário de observações

## Contexto

O Diário de observações lista os lançamentos recortados pela turma e pela disciplina do perfil atual.
Numa área de conhecimento que agrupa descritores, cada disciplina da área é gravada como descritora e a
área ganha uma disciplina agrupadora; a agrupadora e as descritoras aparecem na tela com o nome da área,
e o lançamento pode estar gravado em qualquer uma delas.
A listagem consulta por todas as disciplinas da área agrupada a que a disciplina do filtro pertence,
mantendo no filtro a disciplina que o usuário escolheu.
O relatório Registro de observações consulta pela mesma expansão: a disciplina escolhida no formulário
responde pela área inteira, e a opção de todas as disciplinas das áreas do professor também, do mesmo
jeito que na listagem, então o PDF imprime os lançamentos que a tela mostra.
Fora de área agrupada a expansão devolve a própria disciplina, e o dropdown de disciplinas e as demais
telas que filtram pela disciplina do perfil seguem a disciplina exata.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O perfil do usuário precisa ter turma e disciplina correntes; sem elas a listagem redireciona para a
  tela inicial por falta de turma
- Uma área de conhecimento com descritores agrupados, com lançamento gravado na agrupadora e em pelo menos
  uma descritora da mesma área, na turma do perfil.
  **A base de demonstração não tem essa configuração**: nenhuma das áreas de conhecimento está marcada para
  agrupar descritores e nenhuma disciplina está gravada como descritora ou agrupadora.
  É por isso que os cenários CT-04 a CT-06 e o CT-09 existem no roteiro e não na automação: sem esse dado,
  a tela e o relatório renderizam exatamente o mesmo antes e depois da mudança.
- Para o CT-07, a turma do perfil precisa ter lançamento na data que a listagem mostra. A base de
  demonstração não tem lançamento no ano corrente do perfil, e o cenário pula com motivo quando a
  listagem abre vazia.

## Cenários

### Caso feliz

#### CT-01: a listagem abre pela disciplina do perfil e não traz lançamento de outra

- **Dado que** o usuário está autenticado com turma e disciplina correntes
- **Quando** acessa `/diario-de-observacoes`
- **Então** o filtro de disciplina mostra a disciplina do perfil e nenhuma linha da listagem mostra outra
  disciplina

Oráculo: o rótulo de `#s2id_filter_by_discipline` e as células da coluna Disciplina de `#resources-tbody`.
A coluna mostra o nome da área de conhecimento quando ela agrupa descritores, que é o mesmo nome que o
filtro exibe; a asserção é que nenhuma linha mostre disciplina diferente da que está no filtro.

**Detalhes Técnicos:**
- URL: `/diario-de-observacoes`
- Seletores: `table#resources` (visível), `#s2id_filter_by_discipline .select2-chosen`,
  `#resources-tbody tr` com a coluna de índice 3
- Espera: `toBeVisible({ timeout: 15000 })` em `table#resources`
- Asserção: rótulo do filtro não vazio e conjunto de disciplinas das linhas sem nenhuma disciplina
  diferente da do filtro

### Validações e bordas

#### CT-02: a opção em branco do filtro de disciplina não filtra a listagem

- **Dado que** o usuário está autenticado e a turma do perfil tem lançamentos
- **Quando** acessa `/diario-de-observacoes?filter[by_discipline]=empty`
- **Então** a listagem mostra exatamente os mesmos registros do acesso sem filtro

Oráculo: resumo da paginação (`#page_entries_info`) e coluna Disciplina das linhas, iguais ao acesso sem
filtro. O `empty` é o id da opção em branco que o select2 insere, e escolhê-la significa "sem filtro":
com a expansão da área, o valor precisa continuar sendo descartado antes de virar id de disciplina.

**Detalhes Técnicos:**
- URL: `/diario-de-observacoes` e `/diario-de-observacoes?filter[by_discipline]=empty`
- Seletores: `#page_entries_info`, `#resources-tbody tr`, `#filter_by_discipline` (`data-elements`)
- Espera: `table#resources` visível nas duas navegações
- Asserção: estado da listagem idêntico entre as duas URL, e o primeiro `data-elements` do filtro com id
  `empty`
- Sem lançamento na turma do perfil o cenário fica pulado: zero por zero não distingue filtro descartado
  de filtro aplicado

#### CT-03: escolher a opção em branco no filtro mantém a listagem que estava na tela

- **Dado que** o usuário está autenticado e a turma do perfil tem lançamentos
- **Quando** abre o filtro de disciplina e escolhe a primeira opção, que é a opção em branco
- **Então** a listagem recarregada continua com os mesmos registros e o mesmo resumo

Oráculo: resumo e coluna Disciplina da listagem antes e depois da recarga por AJAX do formulário de filtro.
É o caminho da tela, que manda `filter[by_discipline]=empty` pela URL da requisição, e não só o da URL
escrita à mão do CT-02.

**Detalhes Técnicos:**
- Seletores: `#s2id_filter_by_discipline a.select2-choice`, `#select2-drop .select2-results li:first-child`,
  `#page_entries_info`, `#resources-tbody tr`
- Espera: a resposta da requisição `GET` da listagem disparada pela troca do filtro, sem `sleep`
- Asserção: estado da listagem idêntico ao de antes da recarga
- Mesma condição do CT-02 para pular

### Área de conhecimento agrupada (não automatizável nesta base)

#### CT-04: professor na descritora vê o lançamento da agrupadora e das outras descritoras da área

- **Dado que** o perfil do professor está numa disciplina descritora de uma área que agrupa descritores
- **E que** a turma tem lançamento gravado na disciplina agrupadora e em outra descritora da mesma área
- **Quando** acessa `/diario-de-observacoes`
- **Então** a listagem traz os três lançamentos: o da descritora do perfil, o da agrupadora e o da outra
  descritora

Oráculo: quantidade de linhas de `#resources-tbody` e o resumo da paginação, comparados com os lançamentos
existentes na turma.

#### CT-05: administrador na agrupadora vê os lançamentos das descritoras

- **Dado que** o perfil do administrador está na disciplina agrupadora
- **E que** a turma tem lançamento gravado numa descritora da mesma área
- **Quando** acessa `/diario-de-observacoes`
- **Então** a listagem traz o lançamento da agrupadora e o da descritora

Oráculo: o mesmo do CT-04, com o perfil na agrupadora.

#### CT-06: a expansão da área não alcança disciplina de outra área de conhecimento

- **Dado que** o perfil está numa disciplina de área que agrupa descritores
- **E que** a turma tem lançamento numa disciplina de outra área
- **Quando** acessa `/diario-de-observacoes`
- **Então** a listagem não traz o lançamento da disciplina da outra área

Oráculo: nenhuma linha com a disciplina da outra área, e o total da listagem igual ao dos lançamentos da
área agrupada.

### Relatório Registro de observações

#### CT-07: o relatório entrega os lançamentos que a listagem mostra no mesmo recorte

- **Dado que** a listagem do Diário de observações mostra lançamento na turma e na disciplina do perfil
- **Quando** abre o relatório Registro de observações e pede a mesma turma, a mesma disciplina e o período
  que cobre as datas da listagem
- **Então** o PDF sai com cada uma dessas datas, a turma e a disciplina, e não imprime menos lançamentos
  do que a listagem mostra

Oráculo: o texto extraído do PDF (as células de data, aluno e observação) contra as células de aluno e
data de `#resources-tbody` e o resumo de `#page_entries_info`. É a comparação que a divergência entre a
lista e o relatório quebra: quando o relatório corta lançamento que a tela mostra, falta data no PDF.

**Detalhes Técnicos:**
- URLs: `/diario-de-observacoes` e `/relatorios/registro-de-observacoes`
- Seletores: `#resources-tbody tr` (colunas 1 e 4), `#page_entries_info`,
  `#s2id_filter_by_classroom .select2-chosen`, `#s2id_filter_by_discipline .select2-chosen`;
  no formulário, `#observation_record_report_form_classroom_id`, `_discipline_id`, `_start_at`,
  `_end_at` e `#btn-submit`
- Espera: a resposta de `/turmas/by_unity` antes de abrir o select de turma, e a de
  `/reports/observation_record/disciplines` antes do select de disciplina
- Asserção: cada data da listagem presente no texto do PDF, e o número de células de data do PDF maior ou
  igual ao número de linhas da listagem
- Sem lançamento na turma do perfil o cenário fica pulado: sem PDF não há o que comparar com a listagem

#### CT-08: sem lançamento no recorte, o relatório devolve o formulário com o aviso

- **Dado que** a listagem da turma e da disciplina do perfil abre vazia
- **Quando** pede o relatório da mesma turma e disciplina no período do ano corrente
- **Então** o formulário volta com o aviso de nenhum resultado e nenhum PDF é gerado

Oráculo: o texto do aviso de `alert-danger` na aba do relatório e a ausência do download do PDF. É o
mesmo recorte da listagem vazia, do outro lado: o relatório não imprime lançamento que a tela não mostra.

**Detalhes Técnicos:**
- URL: `/relatorios/registro-de-observacoes`
- Seletores: os mesmos do CT-07, mais `.alert-danger` na aba aberta pelo envio
- Espera: o download do PDF ou o formulário renderizado na aba nova, o que chegar primeiro
- Asserção: nenhum download, e o aviso `Nenhum resultado foi encontrado`
- Com lançamento na turma do perfil o cenário fica pulado, e quem cobre o recorte é o CT-07

#### CT-09: o relatório da disciplina de área agrupada imprime os lançamentos das descritoras

- **Dado que** a disciplina escolhida no formulário pertence a uma área que agrupa descritores
- **E que** a turma tem lançamento gravado na agrupadora e numa descritora da mesma área
- **Quando** pede o relatório da turma, dessa disciplina e do período dos lançamentos
- **Então** o PDF traz os lançamentos das duas disciplinas da área

Oráculo: o mesmo texto de PDF do CT-07, com lançamentos de mais de uma disciplina da área.

**Não verificável nesta base:** depende do dado de área agrupada que a base de demonstração não tem. A
prova da expansão no relatório é `spec/queries/observation_record_report_query_spec.rb`, com registro real
de agrupadora e de descritora.

## Autovalidação do roteiro

- Critérios cobertos: 3 de 3 (o registro da área agrupada aparece para quem está em qualquer disciplina da
  área, nada muda fora de área agrupada, e o relatório imprime o mesmo recorte da listagem).
- Critérios com cenário automatizado: 2 de 3 (o "nada muda fora de área agrupada" fica nos CT-01 a CT-03, e
  o recorte do relatório fica nos CT-07 e CT-08, que rodam na base de demonstração).
- Critérios sem cenário executável aqui: 1 de 3 (a expansão da área agrupada, nos CT-04 a CT-06 e no CT-09,
  depende de um dado que a base não tem).
- Cenários não verificáveis na base do run: 4 de 9 (CT-04, CT-05, CT-06 e CT-09).

| Achado | Decisão | Evidência |
|---|---|---|
| A base de demonstração não tem nenhuma área de conhecimento marcada para agrupar descritores, e nenhuma disciplina gravada como descritora ou agrupadora | A expansão da área não tem como ser exercitada pela tela: CT-04 a CT-06 ficam no roteiro, fora da automação, para quando a base tiver esse dado | `KnowledgeArea.where(group_descriptors: true).count` e `Discipline.where(descriptor: true).count` iguais a zero no banco do tenant do run |
| A turma corrente do perfil usado na sessão não tem lançamento nenhum na base, então a listagem abre vazia | Os cenários que dependem de lançamento (CT-02 e CT-03) pulam com motivo declarado em vez de passar por engano sobre uma listagem de zero linhas | `#page_entries_info` mostrando `0 no total` na abertura da listagem |
| Sem o conserto, a listagem renderiza exatamente o mesmo que com ele nesta base (mesmos registros, mesmo resumo, mesmo filtro) | Os cenários automatizados são guarda de não regressão, não prova da correção: a prova da correção é o spec de controller com registro real de agrupadora e descritora | Listagem capturada com o controller da base e com o do card, com o mesmo resultado |
| O filtro de disciplina do administrador tem uma opção só, a própria disciplina do perfil | O CT-01 não consegue comparar duas disciplinas na mesma tela: ele afirma que nenhuma linha mostra disciplina diferente da do filtro | `data-elements` de `#filter_by_discipline` com a opção em branco e a disciplina do perfil |
| A coluna Disciplina mostra o nome da área, e não o da disciplina, quando a área agrupa descritores | O CT-01 compara o rótulo do filtro com o da coluna, que são o mesmo nome | `app/models/discipline.rb` (`description` da área quando a área agrupa descritores) |
| A turma do perfil da sessão não tem lançamento no ano corrente, e os lançamentos da base estão em turmas de anos anteriores | O CT-07 roda com o perfil apontado para uma turma que tem lançamento (verificado nas duas pontas, e o perfil volta ao estado original) e pula com motivo na base do run | `#page_entries_info` com `0 no total` no perfil do ano corrente e com 4 lançamentos na turma de 2025 |
| Sem área agrupada, a expansão devolve a própria disciplina | O par antes e depois do relatório e da listagem não existe nesta base: os dois lados ficam iguais, e a declaração de dispensa do antes acompanha a captura | `Discipline.ids_with_grouped_area(6) == [6]` com `KnowledgeArea.where(group_descriptors: true).count` zero |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Editar e excluir um lançamento que aparece na lista por vir de outra disciplina da área | A autorização de editar e excluir confere só a permissão da feature, sem olhar autor, turma nem disciplina do lançamento: o lançamento de outra disciplina da área que aparece na lista pode ser editado e excluído. A trava por vínculo é uma correção de autorização própria, fora desta mudança |
| Relatório Registro de observações com área de conhecimento agrupada (CT-09) | O recorte do relatório é coberto pelos CT-07 e CT-08 na base de demonstração; a expansão da área só tem prova no spec de query, porque a base não tem o dado |
| Dropdown de disciplinas e as demais telas que filtram pela disciplina do perfil | Fora do escopo desta mudança, seguem filtrando pela disciplina exata |
| Lançamento gravado em disciplina que não existe mais | O id que não resolve para nenhuma disciplina devolve listagem vazia; coberto pelo spec de controller, sem cenário de tela próprio |
