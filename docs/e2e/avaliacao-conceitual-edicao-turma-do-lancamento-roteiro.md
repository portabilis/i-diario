# Roteiro E2E: edição da avaliação conceitual e a série da turma do lançamento

## Contexto

A tela de edição da avaliação conceitual (`/diario-de-avaliacoes-conceituais/:id/editar`, action `edit` de
`ConceptualExamsController`) monta o formulário em `view_data` (`app/controllers/conceptual_exams_controller.rb:280-297`):
antes de renderizar, ela completa as disciplinas que o lançamento ainda não tem (`add_missing_disciplines`, `:383-389`).

Quais disciplinas faltam sai de `missing_disciplines` (`:391-415`).
A consulta filtra as disciplinas do usuário pelas séries da turma (`disciplines_in_grade_ids`, `:397-402`) e devolve as
que o lançamento não tem.
A linha que escolhe as séries é o ponto do defeito: ela usa a turma do próprio lançamento (`@conceptual_exam.classroom.grades`).

As duas listas da action não vêm do lançamento, e sim do perfil logado:

- `@classrooms` vem de `set_options_by_user` (`:659-666`): para administrador e servidor, `[current_user_classroom]`,
  garantida por `require_current_classroom` (`app/controllers/application_controller.rb:272-278`); para professor,
  `fetch_linked_by_teacher` (`:692-696`), que é o vínculo do professor **na unidade e no ano letivos correntes**,
  filtrado por nota conceitual.
- `@disciplines` vem de `fetch_collections`, que passa por `fetch_unities_classrooms_disciplines_by_teacher`
  (`:491-518`) e restringe pela série do aluno no lançamento.

O defeito tem dois lados, e os dois saem da mesma linha:

- com a lista do professor vazia, `@classrooms.first` é nulo e a tela responde erro 500 em vez de abrir;
- com a lista preenchida, as séries usadas são as da primeira turma do perfil, e não as da turma do lançamento, então a
  disciplina que falta pode ser de outra série.

A autorização da tela não fecha esse caminho: `authorize_classroom_reach` (`app/controllers/concerns/classroom_reach.rb:19-25`)
aceita qualquer turma do vínculo do professor, sem filtro de unidade, ano ou tipo de nota.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run e sessão do professor em `spec/e2e/.auth/teacher.json`, gravada pelo
  projeto `setup` do Playwright com `E2E_TEACHER_EMAIL` definida (não recriar o login).
- O professor é semeado pelo `rake e2e:seed` na entidade do ambiente: o perfil dele tem a turma do lançamento, com
  disciplina, área e ano correntes, e o papel dele permite alterar avaliações conceituais.
- O lançamento semeado guarda conceito só na segunda disciplina da série, então a disciplina do perfil é a linha sem
  valor que o CT-02 procura.

## Cenários

### Caminho do defeito

#### CT-01: editar o lançamento abre o formulário em vez da página de exceção

- **Dado que** o professor logado abre a listagem de avaliações conceituais e escolhe o lançamento da turma do perfil
- **Quando** abre a edição do lançamento
- **Então** o formulário renderiza, com a tabela de componentes curriculares

Oráculo: a URL final e o HTML renderizado.
Com o defeito, `missing_disciplines` chama `grades` em nulo, o `NoMethodError` cai no `rescue_from Exception` de
`ApplicationController`, o alerta `errors.general.error` aparece e a resposta é um redirecionamento para a raiz; com o
conserto, o formulário renderiza com `form.smart-form` e `table#conceptual_exams_values_table`.
Asserção que distingue os dois: a URL final e a tabela na página.

**Detalhes Técnicos:**

- Listagem: `/diario-de-avaliacoes-conceituais`, com as linhas em `#resources-tbody tr` e o "Editar" em
  `a[data-original-title="Editar"]` (o tooltip do Bootstrap move o `title` para `data-original-title` depois do load)
- URL da edição: `/diario-de-avaliacoes-conceituais/:id/editar`
- Linha da tela: `table#conceptual_exams_values_table` (`app/views/conceptual_exams/_form.html.erb:54`) e
  `tbody#conceptual_exam_values` (`:63`), com a linha `td.no_item_found` ("Nenhuma disciplina",
  `config/locales/views/conceptual_exams.yml:12`) quando não há disciplina visível
- Espera: a tabela aparece depois do `GET`; não há chamada assíncrona que a atrase
- Asserção: `toHaveURL` em `/diario-de-avaliacoes-conceituais/\d+/editar`, e `toBeVisible` no formulário e na tabela

#### CT-02: as disciplinas faltantes vêm da série da turma do lançamento

- **Dado que** o lançamento da turma do perfil tem conceito só na segunda disciplina da série
- **e que** a disciplina do perfil é a primeira da série e está sem valor no lançamento
- **Quando** abre a edição do lançamento
- **Então** a tabela mostra a linha dessa disciplina, com o seletor de conceito vazio, ao lado da linha que já tem
  conceito

Oráculo: as linhas do `tbody#conceptual_exam_values`.
A disciplina que falta aparece como linha sem valor, e o conjunto de linhas distingue as duas origens das séries.

**Detalhes Técnicos:**

- Seletores: `#conceptual_exam_values tr.nested-fields` (a linha da disciplina traz o nome em `td` e o conceito em
  `input[name$="[value]"]`, porque o select2 é um input hidden, `app/inputs/select2_input.rb`), e o agrupamento por
  área em `tr.knowledge-area-table-row`
- Asserção: presença da linha da disciplina do perfil com o campo de valor, que é a primeira linha da tabela

## Navegação desta fase

Conferido na tela com a sessão do professor semeado, na turma "3° Ano 1 - M" (2026):

- `/diario-de-avaliacoes-conceituais` lista os lançamentos da turma, com o status "Incompleto" em cada linha;
- o "Editar" da primeira linha abre a edição do lançamento da turma, e a resposta é o formulário com
  `form.smart-form` e `#conceptual_exam_values_table`;
- a tabela traz a área "Linguagens" com "Língua Portuguesa" sem valor e com o seletor de conceito, e "Arte" com o
  conceito "Excelente (A)" do lançamento semeado.

## Autovalidação do roteiro

- Critérios do pedido: 2 de 2 cobertos por cenário.
  1. "a edição abre em vez de devolver erro 500 quando a lista de turmas do usuário vem vazia" rastreia em CT-01.
  2. "as disciplinas que faltam no lançamento vêm da série da turma do lançamento" rastreia em CT-02.
- Cenários com rastreio: 2 de 2.
- Cenários navegados: 2 de 2.
- Divergências contra o critério de aceite: nenhuma.

| Achado | Decisão | Evidência |
|---|---|---|
| O CT-01 exercita a edição com o perfil do professor semeado, e a condição original do defeito, a lista de turmas do perfil vazia, não existe nesse perfil | O ramo da lista vazia fica coberto pelo spec de controller, que zera o `TeacherClassroomAndDisciplineFetcher` e confere que o `GET #edit` renderiza o formulário | `spec/controllers/conceptual_exams_controller_spec.rb:325-341` |
| A tabela mostra a disciplina faltante e a que já tem conceito juntas, separadas por área de conhecimento | O CT-02 confere a linha, não a área: o agrupamento por área é do layout e não depende da série | `tr.knowledge-area-table-row` na tabela renderizada |
| O conceito é um select2 sobre um input hidden, e não um `<select>` | O seletor do spec é o input de valor, e não o elemento visível do select2 | `app/inputs/select2_input.rb` e `#conceptual_exam_values tr.nested-fields` |
