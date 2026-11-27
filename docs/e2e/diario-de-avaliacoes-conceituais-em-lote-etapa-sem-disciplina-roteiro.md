# Roteiro E2E: Listagem do diário de avaliações conceituais em lote quando a etapa não tem lançamento na disciplina

## Contexto

A tela "Diário de avaliações conceituais em lote" (`/diario-de-avaliacoes-conceituais-em-lote`, action `index` de
`ConceptualExamsInBatchsController`) lista uma linha por turma e etapa em que o professor tem lançamento de avaliação
conceitual.

O lançamento é um registro por aluno, turma e etapa, compartilhado pelos professores da turma: os conceitos de cada
disciplina são valores desse mesmo registro (`app/models/conceptual_exam.rb:22-24`).
A listagem filtra por unidade, turma e professor, não pela disciplina do perfil (`app/controllers/conceptual_exams_in_batchs_controller.rb:12-25`),
então uma etapa aparece na lista quando a turma tem lançamento nela em qualquer disciplina do professor.
Basta a etapa ter lançamento em outra disciplina e nenhum valor na disciplina escolhida no perfil.

Cada linha monta os links "Editar" e "Excluir" com a data do lançamento
(`app/views/conceptual_exams_in_batchs/_resources.html.erb:21-29`), e essa data vem de
`first_conceptual_exam_by_params` (`app/helpers/conceptual_exam_helper.rb:63-70`).
Quando nenhum lançamento da etapa tem valor na disciplina do perfil, a data vem de qualquer lançamento da turma
naquela etapa; sem esse recurso, a linha chamaria `.recorded_at` em `nil` e a listagem inteira responderia com a
página de exceção (500).

O contrato é: a listagem abre, a linha da etapa aparece com o status "Incompleto" e o botão "Editar" leva ao
lançamento da etapa, com a data do lançamento da turma naquela etapa.

Este roteiro cobre o critério de aceite da issue: a tela volta a abrir e os botões da linha funcionam como nas demais
linhas.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração.
- Sessão do professor em `spec/e2e/.auth/teacher.json`, gravada pelo projeto `setup` do Playwright com
  `E2E_TEACHER_EMAIL` definida (não recriar o login).
- O professor é semeado pelo `rake e2e:seed`: o perfil dele tem professor, turma e disciplina correntes, senão os
  `before_action` de `require_current_classroom` e `require_current_teacher` redirecionam para a tela inicial.
- O vínculo do professor com a turma tem `allow_absence_by_discipline` maior que zero, que o seed grava.
  O `require_specific_teacher` devolve para a tela inicial com "Este recurso foi desenvolvido apenas para professores
  de áreas especificas" quando esse valor é zero (`app/controllers/conceptual_exams_in_batchs_controller.rb:347-353`).
- O lançamento semeado tem conceito só na segunda disciplina da série, e a disciplina do perfil é a primeira: a etapa
  entra na lista sem dar valor na disciplina corrente.

## Cenários

### Caminho do defeito

#### CT-01: a listagem abre com a etapa que não tem lançamento na disciplina do perfil

- **Dado que** o perfil está alocado em uma turma cuja etapa tem lançamento de avaliação conceitual só em outra
  disciplina
- **Quando** abre o "Diário de avaliações conceituais em lote"
- **Então** a listagem renderiza a linha daquela etapa, com o status "Incompleto" e os botões "Editar" e "Excluir",
  e não a página de exceção

Oráculo: o HTML que o navegador renderiza em `/diario-de-avaliacoes-conceituais-em-lote`. Com o defeito, a resposta é
a página de exceção do Rails e não existe `table#resources`; com o conserto, a tabela renderiza e a linha da etapa tem
o link "Editar".

**Detalhes Técnicos:**
- URL da listagem: `/diario-de-avaliacoes-conceituais-em-lote`
- Título do documento: "Diário de avaliações conceituais em lote"
- Tabela de registros: `table#resources`, corpo `#resources-tbody`
- Linha da etapa: `#resources-tbody tr` que contém o link "Editar"
- Coluna de status: `.label-warning` com o texto de `ConceptualExamStatus::INCOMPLETE` ("Incompleto")
- Botões da linha: `a.btn-success` ("Editar") e `a.btn-danger` ("Excluir"); o tooltip do Bootstrap move o `title`
  para `data-original-title` depois do load, então a classe é o seletor estável
- Asserção: caminho `/diario-de-avaliacoes-conceituais-em-lote` depois do `goto`, título do documento, tabela visível,
  status "Incompleto" e os dois botões visíveis

#### CT-02: "Editar" da linha abre o lançamento da etapa com a data do lançamento da turma

- **Dado que** a listagem renderizou a linha da etapa sem valor na disciplina do perfil
- **Quando** clica em "Editar"
- **Então** a tela de lançamento em lote abre com a turma e a etapa da linha e com a data do lançamento da turma
  naquela etapa, pronta para receber os conceitos da disciplina do perfil

Oráculo: a tela de edição em lote (`form.smart-form.conceptual_exam` e `#conceptual_exam_values_table`) com o campo
`recorded_at` preenchido. O link carrega a data em `conceptual_exam[recorded_at]`, e o `create` revalida essa data
(`step_belongs_to_date?` e `school_day?`, `app/controllers/conceptual_exams_in_batchs_controller.rb:67-79`): data
vazia ou fora da etapa volta para a tela de novo lançamento com erro, em vez de abrir a etapa.

**Detalhes Técnicos:**
- `href` do link "Editar" na linha: `conceptual_exams_in_batchs_path` com `conceptual_exam[classroom_id]`,
  `conceptual_exam[step_id]`, `conceptual_exam[step_number]`, `conceptual_exam[recorded_at]` e
  `conceptual_exam[discipline_id]` (método `POST`)
- A data do link é o que o CT-02 compara com o campo `#conceptual_exam_recorded_at` da tela de destino, no formato
  `dd/mm/aaaa`
- Asserção: `form.smart-form.conceptual_exam` e `#conceptual_exam_values_table` visíveis, e o campo de data com o
  valor do `href`

### Não regressão

#### CT-03: a etapa com valor na disciplina do perfil continua com a data do lançamento da disciplina

- **Dado que** a etapa tem lançamento com valor na disciplina do perfil
- **Quando** abre a listagem e clica em "Editar"
- **Então** a data do link é a do lançamento que tem valor na disciplina do perfil, e não a de outro lançamento da
  turma naquela etapa

Oráculo: a data no `href` do link e no campo `recorded_at` da tela de edição. A tela não mostra a data na listagem,
então a comparação é entre o link e a tela de destino, e entre o resultado e a data do lançamento da disciplina.

Não automatizado: separar "a data veio do lançamento da disciplina" de "a data veio de outro lançamento da mesma
etapa" exige dois lançamentos com datas diferentes na mesma etapa, dado que a base de demonstração não tem (todos os
lançamentos de uma etapa compartilham a data). O primeiro ramo do helper, que preserva o comportamento das linhas que
já funcionavam, fica coberto por `spec/helpers/conceptual_exam_helper_spec.rb`.

### Exclusão pela linha

#### CT-04: "Excluir" na etapa sem conceito da disciplina avisa e não exclui nada

- **Dado que** a etapa não tem conceito da disciplina do perfil
- **Quando** clica em "Excluir" e confirma o diálogo
- **Então** a listagem volta com o aviso `Não havia conceitos desta disciplina para excluir nesta etapa.` e a etapa
  continua listada

Oráculo: a mensagem de retorno da listagem (`config/locales/views/conceptual_exams_in_batchs.yml:8`, chave
`destroy_nothing`) e a contagem de linhas da tabela.

#### CT-05: "Excluir" na etapa com conceito da disciplina mantém o lançamento de outra disciplina

- **Dado que** a etapa tem conceito da disciplina do perfil e das outras disciplinas
- **Quando** clica em "Excluir" e confirma o diálogo
- **Então** a listagem volta com `Avaliações conceituais foram excluídas com sucesso!`, e a etapa continua listada
  porque o lançamento ainda guarda conceito de outra disciplina

Oráculo: a mensagem de sucesso (`config/locales/views/conceptual_exams_in_batchs.yml:6`, chave `destroy_success`) e a
linha da etapa depois da exclusão (`app/services/conceptual_exams_in_batchs/destroy_multiple.rb`: o lançamento só é
apagado quando fica sem nenhum conceito de nenhuma disciplina).

**Detalhes Técnicos:**
- Ação: o link `a.btn-danger` da linha, com `method: :delete` e `data-confirm`, então o diálogo nativo é aceito antes
  do clique
- `href`: `/diario-de-avaliacoes-conceituais-em-lote/destroy_multiple` com `conceptual_exam[classroom_id]`,
  `conceptual_exam[discipline_id]`, `conceptual_exam[recorded_at]`, `conceptual_exam[step_id]` e
  `conceptual_exam[step_number]` da linha
- Mensagem: `#flash-messages .alert`

Os dois cenários estão em `test.fixme` no spec, porque o clique é irreversível e altera o lançamento que os outros
specs leem em paralelo: o CT-05 apaga o conceito da disciplina do perfil, e a pré-condição do CT-04 (nenhum conceito
dessa disciplina na etapa) cai assim que o CT-03 do roteiro do alcance reenvia o formulário da mesma etapa.
A listagem não distingue a etapa sem conceito da disciplina da etapa com conceito, então o spec não pode decidir em
tempo de execução qual dos dois casos está diante dele.
Habilitar os dois pede um segundo lançamento semeado só para a exclusão, ou um grupo serial isolado dos demais specs.

## Navegação desta fase

Conferido na tela com a sessão do professor semeado, na turma "3° Ano 1 - M" (2026):

- `/diario-de-avaliacoes-conceituais-em-lote` lista uma linha, com a etapa "3º Trimestre (01/07/2026 a 30/12/2026)",
  o status "Incompleto" e os botões "Visualizar" (desabilitado), "Editar" e "Excluir";
- o "Editar" abre o formulário de valores, com `form.smart-form.conceptual_exam` e
  `#conceptual_exam_values_table`, a data do campo igual à do `href` do link, e as colunas dos dois alunos da
  turma na disciplina do perfil.

## Autovalidação do roteiro

- Critérios do pedido: 2 de 2 cobertos por cenário.
  1. "a tela volta a abrir" rastreia em CT-01.
  2. "os botões funcionando como nas demais linhas" rastreia em CT-02, e a parte que a tela não distingue fica
     declarada em CT-03.
- Cenários com rastreio: 5 de 5 (CT-01 e CT-02 no critério da abertura e dos botões; CT-03 no ramo que já funcionava
  e não pode regredir; CT-04 e CT-05 na exclusão pela linha).
- Cenários navegados: 2 de 5, CT-01 e CT-02. CT-03 depende de dois lançamentos com datas diferentes na mesma etapa, e
  CT-04 e CT-05 são escritas irreversíveis no lançamento semeado.
- Divergências contra o critério de aceite: nenhuma.

| Achado | Decisão | Evidência |
|---|---|---|
| A tela só abre com o vínculo que permite lançar faltas por componente, e a base de demonstração não tem nenhum | O pré-requisito fica no roteiro e o seed do professor grava o vínculo com `allow_absence_by_discipline = 1` | `app/controllers/conceptual_exams_in_batchs_controller.rb:347-353` e `app/services/e2e_teacher_seeder.rb` |
| A etapa sem valor na disciplina do perfil precisa de um lançamento em outra disciplina para existir | O seed grava o lançamento com conceito só na segunda disciplina da série | `app/services/e2e_teacher_seeder.rb` e a linha "Incompleto" da navegação acima |
| A listagem não mostra a data do link, então "a data veio do lançamento da disciplina" não é observável nela | CT-03 compara o `href` do link com o campo `recorded_at` da tela de destino e fica fora da automação pela falta de dois lançamentos com datas diferentes na mesma etapa | `app/views/conceptual_exams_in_batchs/_resources.html.erb:27` e `app/views/conceptual_exams_in_batchs/edit_multiple.html.erb:31-33` |
| O status da linha já trata a etapa sem valor na disciplina, e marca "Incompleto" | CT-01 confere o rótulo de status na linha, que é o que o usuário vê junto com o botão | `app/controllers/conceptual_exams_in_batchs_controller.rb:298-345` |
| O "Excluir" é irreversível e altera o lançamento que os outros specs leem em paralelo | CT-04 e CT-05 ficam em `test.fixme`, com o motivo no arquivo | `spec/e2e/diario-de-avaliacoes-conceituais-em-lote-etapa-sem-disciplina.spec.js` e `app/services/conceptual_exams_in_batchs/destroy_multiple.rb` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| CT-03, a data da linha que tem valor na disciplina do perfil | Exige dois lançamentos com datas diferentes na mesma etapa, dado que a base não tem |
| CT-04 e CT-05, a exclusão pela linha | O clique apaga conceito do lançamento semeado que os outros specs leem em paralelo, e a listagem não distingue a etapa com conceito da etapa sem conceito antes do clique |
