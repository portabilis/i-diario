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

- Aplicação acessível na `E2E_BASE_URL` do run e sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Perfil com professor, turma e disciplina correntes e a permissão de alterar avaliações conceituais.
- CT-01: perfil de **professor** cujo vínculo, na unidade e no ano letivos do perfil, não tenha turma com nota
  conceitual, e um lançamento de avaliação conceitual de uma turma que o vínculo do professor alcança.
- CT-02: lançamento cuja turma pertença a uma série cujas disciplinas do calendário difiram das disciplinas da série da
  primeira turma da lista do perfil, com o lançamento sem valor na disciplina em questão.

## Cenários

### Caminho do defeito

#### CT-01: editar o lançamento abre o formulário em vez da página de exceção

- **Dado que** a lista de turmas do professor logado, filtrada por nota conceitual na unidade e no ano correntes, está
  vazia
- **e que** o lançamento aberto pertence a uma turma do vínculo do professor
- **Quando** abre a edição do lançamento
- **Então** o formulário renderiza, com a tabela de componentes curriculares

Oráculo: a resposta do `GET` e o HTML renderizado.
Com o defeito, `missing_disciplines` chama `grades` em nulo, o `NoMethodError` cai no `rescue_from Exception` de
`ApplicationController`, o alerta `errors.general.error` aparece e a resposta é um redirecionamento para a raiz; com o
conserto, o formulário renderiza com `form.smart-form` e `table#conceptual_exams_values_table`.
Asserção que distingue os dois: a URL final e a tabela na página.

**Detalhes Técnicos:**

- URL da edição: `/diario-de-avaliacoes-conceituais/:id/editar`
- Linha da tela: `table#conceptual_exams_values_table` (`app/views/conceptual_exams/_form.html.erb:54`) e
  `tbody#conceptual_exam_values` (`:63`), com a linha `td.no_item_found` ("Nenhuma disciplina",
  `config/locales/views/conceptual_exams.yml:12`) quando não há disciplina visível
- Espera: a tabela aparece depois do `GET`; não há chamada assíncrona que a atrase
- Asserção: `toBeVisible` na tabela e na URL final, que tem de continuar em `/editar`

#### CT-02: as disciplinas faltantes vêm da série da turma do lançamento

- **Dado que** a série da turma do lançamento tem uma disciplina atribuída no calendário da etapa, e a série da primeira
  turma da lista do perfil não tem
- **e que** o lançamento não tem valor nessa disciplina
- **Quando** abre a edição do lançamento
- **Então** a tabela mostra a linha vazia dessa disciplina, e não a linha que só a série da primeira turma do perfil teria

Oráculo: as linhas do `tbody#conceptual_exam_values`.
A disciplina que falta aparece como linha sem valor, e o conjunto de linhas distingue as duas origens das séries.

**Detalhes Técnicos:**

- Seletores: `#conceptual_exam_values tr` (a linha da disciplina traz o nome em `td` e o campo de conceito em
  `select`), e o agrupamento por área em `tr.knowledge-area-table-row`
- Asserção: presença da linha da disciplina da série do lançamento e ausência da linha da série da primeira turma do
  perfil

## Autovalidação do roteiro

- Critérios do pedido: 2 de 2 cobertos por cenário.
  1. "a edição abre em vez de devolver erro 500 quando a lista de turmas do usuário vem vazia" rastreia em CT-01.
  2. "as disciplinas que faltam no lançamento vêm da série da turma do lançamento" rastreia em CT-02.
- Cenários com rastreio: 2 de 2.
- Cenários navegados: 0 de 2, pelos motivos da tabela abaixo e da seção seguinte.
- Divergências contra o critério de aceite: nenhuma observada, e nenhuma pôde ser observada sem a tela.

| Achado | Decisão | Evidência |
|---|---|---|
| O CT-01 vive no ramo do professor, e a única sessão do ambiente é de administrador. Para administrador `@classrooms` é `[current_user_classroom]`, e `require_current_classroom` redireciona antes se ela for nula, então o defeito não acontece | CT-01 fica em `test.fixme`, com o motivo no arquivo | `app/controllers/conceptual_exams_controller.rb:661` e `app/controllers/application_controller.rb:272-278`; o usuário do `.env.e2e` tem um papel só, o de administrador (`app/models/user.rb:387`), e a troca de perfil pela tela só oferece esse papel (`app/javascript/components/ProfileChanger.vue`) |
| A tela não abre em nenhum lançamento com o perfil do run: os 32 lançamentos da base pertencem a turmas de 2023, 2024 e 2025, e o perfil está em 2026 | A navegação do CT-01 e do CT-02 exige trocar o perfil (ano, turma, professor e disciplina), o que escreve no banco de demonstração | `ConceptualExam.distinct.pluck(:classroom_id)` devolve 36, 42, 44, 64, 92 e 108; o perfil do run é a turma 136; a listagem abre com "Nenhum registro encontrado" e `/diario-de-avaliacoes-conceituais/9/editar` volta para a listagem com o aviso "Este registro pertence ao ano 2023, mas o ano selecionado no perfil é 2026" (`app/controllers/conceptual_exams_controller.rb:649-657`) |
| Mesmo com o perfil em 2025 e uma turma com lançamentos, o CT-02 não tem diferença para mostrar: em nenhum dos 32 lançamentos as duas origens de série produzem conjuntos diferentes de disciplinas faltantes | CT-02 fica em `test.fixme`, com o motivo no arquivo | sonda que replica `missing_disciplines` para todos os lançamentos, com o perfil em 2026/turma 136 e em 2025/turma 92: nenhuma diferença nos dois |
| No lançamento da turma Pré I, a série tem disciplinas diferentes das da primeira turma do perfil, e ainda assim a tela não muda: `@disciplines` é filtrado pela série do aluno (`app/controllers/conceptual_exams_controller.rb:491-518`) e fica vazio para aquele aluno | O CT-02 exige não só séries diferentes, mas uma disciplina visível nas duas pontas; a tela do Pré I abre como "Nenhuma disciplina" nas duas versões | a edição do lançamento da turma Pré I renderiza `td.no_item_found` com e sem o conserto |

## Navegação desta fase

O que foi conferido na tela, com o perfil do run (ano 2026, turma 6º Ano 1 - M):

- a listagem `/diario-de-avaliacoes-conceituais` abre e mostra "Nenhum registro encontrado", porque nenhum lançamento
  pertence à turma do perfil;
- `/diario-de-avaliacoes-conceituais/9/editar` volta para a listagem com o aviso de ano do perfil, que é a guarda de
  `redirect_to_index_if_classroom_year_mismatch`.

Para ver a tela que o card muda, o perfil foi trocado pela tela de perfil (`/current_role`, ano 2025, turma
"1° Ano 1 - V", professor e disciplina correntes) e devolvido ao estado original no fim da fase (ano 2026, turma
"6º Ano 1 - M", mesmo professor, mesma disciplina e mesma área), conferido no registro do usuário.
Com esse perfil:

- a listagem mostra os 10 lançamentos da turma, e o "Editar" da primeira linha abre o formulário com a disciplina e o
  conceito do lançamento;
- `/diario-de-avaliacoes-conceituais/40/editar`, lançamento de uma turma fora da lista do perfil, abre o formulário com
  "Nenhuma disciplina", nas duas versões do código.

## Não verificado nesta fase

Nenhum dos dois cenários foi executado.
O bloqueio é de sessão e de dado, não de código: o defeito só acontece no perfil de professor, e a única sessão do
ambiente é a do administrador; a tela do lançamento não abre com o perfil do run, e nenhum lançamento da base
distingue as duas origens de série.

O defeito está coberto por teste automatizado na suíte RSpec, no arquivo do controller do card, que reproduz o
`NoMethodError` e confere que o `GET #edit` renderiza o formulário.
