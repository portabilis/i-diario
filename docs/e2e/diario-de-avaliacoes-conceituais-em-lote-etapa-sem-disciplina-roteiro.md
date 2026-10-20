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
Quando a etapa não tinha valor na disciplina do perfil, o helper devolvia `nil` e a linha chamava `.recorded_at` em
`nil`: a listagem respondia com a página de exceção (500) e nenhuma linha daquela página abria.

O contrato é: a listagem abre, a linha da etapa aparece com o status "Incompleta" e o botão "Editar" leva ao
lançamento da etapa, com a data do lançamento da turma naquela etapa.

Este roteiro cobre o critério de aceite da issue: a tela volta a abrir e os botões da linha funcionam como nas demais
linhas.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração.
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- O perfil precisa ter professor, turma e disciplina correntes, senão os `before_action` de `require_current_classroom`
  e `require_current_teacher` redirecionam para a tela inicial.
- O vínculo do professor com a turma precisa permitir lançar faltas por componente
  (`teacher_discipline_classrooms.allow_absence_by_discipline` diferente de zero).
  O `require_specific_teacher` devolve para a tela inicial com "Este recurso foi desenvolvido apenas para professores
  de áreas especificas" quando esse valor é zero (`app/controllers/conceptual_exams_in_batchs_controller.rb:345-350`).
- Uma etapa da turma do perfil com lançamento em pelo menos uma disciplina que **não** seja a disciplina do perfil.
  É esse lançamento que coloca a linha na lista sem dar valor na disciplina corrente.

## Cenários

### Caminho do defeito

#### CT-01: a listagem abre com a etapa que não tem lançamento na disciplina do perfil

- **Dado que** o perfil está alocado em uma turma cuja etapa tem lançamento de avaliação conceitual só em outra
  disciplina
- **Quando** abre o "Diário de avaliações conceituais em lote"
- **Então** a listagem renderiza a linha daquela etapa, com o status "Incompleta" e os botões "Editar" e "Excluir",
  e não a página de exceção

Oráculo: o HTML que o navegador renderiza em `/diario-de-avaliacoes-conceituais-em-lote`. Com o defeito, a resposta é
a página de exceção do Rails e não existe `table#resources`; com o conserto, a tabela renderiza e a linha da etapa tem
o link "Editar".

**Detalhes Técnicos:**
- URL da listagem: `/diario-de-avaliacoes-conceituais-em-lote`
- Título do documento: "Diário de avaliações conceituais em lote"
- Tabela de registros: `table#resources`, corpo `#resources-tbody`
- Linha da etapa: `#resources-tbody tr` que contém o link "Editar"
- Coluna de status: `.label-warning` com o texto de `ConceptualExamStatus::INCOMPLETE` ("Incompleta")
- Se o `before_action` devolver para `/`, o cenário não roda: a tela depende do vínculo com lançamento de faltas por
  componente, e a base de demonstração não tem nenhum

#### CT-02: "Editar" da linha abre o lançamento da etapa com a data do lançamento da turma

- **Dado que** a listagem renderizou a linha da etapa sem valor na disciplina do perfil
- **Quando** clica em "Editar"
- **Então** a tela de lançamento em lote abre com a turma e a etapa da linha e com a data do lançamento da turma
  naquela etapa, pronta para receber os conceitos da disciplina do perfil

Oráculo: a tela de edição em lote (`form.smart-form.conceptual_exam` e `#conceptual_exam_values_table`) com o campo
`recorded_at` preenchido. O link carrega a data em `conceptual_exam[recorded_at]`, e o `create` revalida essa data
(`step_belongs_to_date?` e `school_day?`, `app/controllers/conceptual_exams_in_batchs_controller.rb:65-78`): data
vazia ou fora da etapa volta para a tela de novo lançamento com erro, em vez de abrir a etapa.

**Detalhes Técnicos:**
- `href` do link "Editar" na linha: `conceptual_exams_in_batchs_path` com `conceptual_exam[classroom_id]`,
  `conceptual_exam[step_id]`, `conceptual_exam[step_number]`, `conceptual_exam[recorded_at]` e
  `conceptual_exam[discipline_id]` (método `POST`)
- A data do link é o que o CT-02 compara com o campo `#conceptual_exam_recorded_at` da tela de destino
- Seletor do botão: link com o texto "Editar" (o rótulo vem de `helpers.links.edit_html`)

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

## Navegação no ambiente do run

A tela não foi verificada neste run, e a navegação parou nos `before_action`, antes de qualquer render.

- Perfil autenticado: `admin@portabilis.com.br`, papel Administrador, assumindo o professor 7 na turma 136 com a
  disciplina 6.
- Em `/diario-de-avaliacoes-conceituais-em-lote`, a resposta foi um redirect para `/` com o aviso "Este recurso foi
  desenvolvido apenas para professores de áreas especificas", que é o `require_specific_teacher`
  (`app/controllers/conceptual_exams_in_batchs_controller.rb:345-350`).
- A alocação foi trocada pela tela "Alterar perfil" para a turma 92 (1° Ano 1 - V), que tem lançamentos de avaliação
  conceitual, e a resposta foi o mesmo redirect com o mesmo aviso.
  A alocação foi devolvida para a turma 136 e a disciplina 6 ao final.
- `teacher_discipline_classrooms.allow_absence_by_discipline` vale zero em todos os 603 vínculos da base de
  demonstração, e o valor vem do i-Educar (`permite_lancar_faltas_componente`,
  `app/services/ieducar_synchronizers/teacher_discipline_classrooms_synchronizer.rb:155-157`): nenhum perfil do demo
  abre a tela, nem antes nem depois da correção.
- Mesmo com a tela acessível, o defeito exige um lançamento de etapa sem valor na disciplina do perfil, e a base de
  demonstração não tem esse caso: os 32 lançamentos cobrem todas as disciplinas que cada professor leciona na turma
  correspondente, nas 6 turmas que têm lançamento.

Os cenários CT-01 e CT-02 estão escritos em `spec/e2e/diario-de-avaliacoes-conceituais-em-lote-etapa-sem-disciplina.spec.js`
e ficam em `test.skip` enquanto o perfil não tiver vínculo com lançamento de faltas por componente e uma etapa com
lançamento fora da disciplina do perfil.

## Autovalidação do roteiro

- Critérios do pedido: 2 de 2 cobertos por cenário.
  1. "a tela volta a abrir" rastreia em CT-01.
  2. "os botões funcionando como nas demais linhas" rastreia em CT-02, e a parte que a tela não distingue fica
     declarada em CT-03.
- Cenários com rastreio: 3 de 3 (CT-01 e CT-02 no critério da abertura e dos botões; CT-03 no ramo que já funcionava
  e não pode regredir).
- Cenários navegados no run: 0 de 3, pelos dois bloqueios de dado descritos em "Navegação no ambiente do run".
- Divergências contra o critério de aceite: nenhuma observada, porque a tela não foi alcançada.

| Achado | Decisão | Evidência |
|---|---|---|
| A tela redireciona para `/` antes de renderizar, com o aviso de professor de área específica | CT-01 e CT-02 saem da automação do run e ficam em `test.skip` enquanto o vínculo do perfil tiver `allow_absence_by_discipline` zero | `app/controllers/conceptual_exams_in_batchs_controller.rb:345-350` e resposta observada em `/diario-de-avaliacoes-conceituais-em-lote` |
| A base de demonstração não tem etapa com lançamento fora da disciplina do perfil | Sem esse dado, a linha do defeito não existe e o `antes` não se reproduz; a correção fica coberta por `spec/helpers/conceptual_exam_helper_spec.rb` e `spec/views/conceptual_exams_in_batchs/_resources.html.erb_spec.rb` | 32 lançamentos em 6 turmas, todos com valor nas disciplinas que o professor leciona na turma |
| A listagem não mostra a data do link, então "a data veio do lançamento da disciplina" não é observável nela | CT-03 compara o `href` do link com o campo `recorded_at` da tela de destino e fica fora da automação pela falta de dois lançamentos com datas diferentes na mesma etapa | `app/views/conceptual_exams_in_batchs/_resources.html.erb:27` e `app/views/conceptual_exams_in_batchs/edit_multiple.html.erb:31-33` |
| O status da linha já trata a etapa sem valor na disciplina, e marca "Incompleta" | CT-01 confere o rótulo de status na linha, que é o que o usuário vê junto com o botão | `app/controllers/conceptual_exams_in_batchs_controller.rb:295-340` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| CT-03, a data da linha que tem valor na disciplina do perfil | Exige dois lançamentos com datas diferentes na mesma etapa, dado que a base não tem |
| Botão "Excluir" da mesma linha | `ConceptualExamsInBatchs::DestroyMultiple` apaga todos os lançamentos da turma na etapa, inclusive os das outras disciplinas: exercitar isso na base de demonstração é escrita destrutiva |
| Criação do lançamento parcial para o `antes` | Criar dado de teste no banco da demonstração está fora do que a fase faz |
