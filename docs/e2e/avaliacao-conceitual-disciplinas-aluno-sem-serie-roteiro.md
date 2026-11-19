# Roteiro E2E: avaliação conceitual sem disciplinas para aluno sem série na turma

## Contexto

O formulário do diário de avaliações conceituais (`/diario-de-avaliacoes-conceituais/novo`) escolhe
Escola, Turma, Etapa, Data e Aluno, e monta a tabela de Componentes curriculares com as disciplinas
da série do aluno na turma
(`app/assets/javascripts/views/conceptual_exams/form.js`, `fetchDisciplines`).

Ao trocar o aluno, a tela chama `GET /disciplinas` com `conceptual=true`, a turma, a etapa e o
aluno. O ramo conceitual da ação
(`app/controllers/disciplines_controller.rb:26`) busca a série do aluno na turma em
`classrooms_grades` e, sem ela, estourava em `.first.grade_id`: a resposta era o erro do servidor, e
a tela mostrava o alerta "Ocorreu um erro ao buscar as disciplinas da turma selecionada.".

O contrato é: sem a série do aluno na turma não há matriz para filtrar as disciplinas, então a ação
responde `200` com a lista vazia, e a tela fica com o aviso de "Nenhuma disciplina" no lugar do
alerta de erro.

O oráculo é o status e o corpo da resposta da busca de disciplinas, e a tela do formulário com o
aluno escolhido: com o defeito, o alerta de erro da busca de disciplinas; com o conserto, nenhum
alerta e o aviso de tabela vazia.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Sessão com professor corrente: a ação devolve antes do ramo conceitual sem
  `current_teacher` (`app/controllers/disciplines_controller.rb:12`). Na base de demonstração a
  sessão de administrador já traz um professor assumido (`assumed_teacher_id`), e o spec reprova se
  ele faltar, em vez de passar sem exercitar o cenário
- Turma do perfil com etapa no calendário e com alunos na data corrente

## Cenários

### CT-01: aluno sem série na turma recebe a lista vazia em vez do erro

- **Dado que** a pessoa está na tela do diário de avaliações conceituais, com turma, etapa e aluno
  escolhidos, e o aluno não tem série na turma
- **Quando** a tela busca as disciplinas do aluno
- **Então** a resposta é `200` com a lista vazia, a tabela fica com o aviso de nenhuma disciplina e o
  alerta "Ocorreu um erro ao buscar as disciplinas da turma selecionada." não aparece

A base de demonstração não tem aluno na lista da turma sem série: os alunos que o formulário lista
vêm de `fetch_students`, que só devolve quem tem entrelaçamento com a série da turma
(`app/services/student_enrollments_list.rb`). A varredura de todas as turmas da base por aluno da
lista sem `classrooms_grades` não achou nenhum par, então o caminho de escolher o aluno pela tela não
é alcançável com os dados do run.

O que a base tem é aluno da rede fora da lista da turma, e é esse o caso que o CT-01 exercita pelo
endpoint que a tela chama, com o aluno da turma junto como controle, reprovando se a ação voltar a
estourar para qualquer aluno.
Estar fora da lista da turma não prova que o aluno não tenha série nela: a lista também filtra por
data e disciplina.
Por isso o oráculo do spec é a ação responder uma lista, sem estourar, e não o conteúdo dela; o
contrato de lista vazia para aluno sem série fica no spec de controller, que monta o cenário exato.

O par de capturas da tela usa o formulário aberto e o aluno escolhido no próprio select, pelo mesmo
caminho de JS que a seleção usa; o aluno é de outra turma porque é o que a base tem. A rota de
`exam_rules` foi respondida com `null` nas duas capturas: ela estoura pelo mesmo dado faltante, fora
do escopo desta correção, e o alerta dela encobriria o da busca de disciplinas.

**Detalhes Técnicos:**
- URL do formulário: `/diario-de-avaliacoes-conceituais/novo`; com a base de demonstração a sessão
  de administrador abre a listagem com a disciplina corrente sem nota conceitual, e o formulário só
  abre numa turma com nota conceitual
- Endpoint da tela: `GET /disciplinas?classroom_id=<turma>&step_id=<etapa>&conceptual=true&student_id=<aluno>&format=json`
- Para o aluno sem série a resposta é `200` com `[]`; com o defeito é uma resposta de erro
- Etapas da turma: `GET /diario-de-avaliacoes-conceituais/find_step_number_by_classroom?classroom_id=<turma>&format=json`
- Alunos da turma: `GET /diario-de-avaliacoes-conceituais/fetch_students?classroom_id=<turma>&discipline_id=<disciplina>&date=<dd/mm/aaaa>&format=json`
- Alunos da rede, para o caso sem série: `GET /alunos/search_autocomplete?q=a&format=json`
- Spec: `spec/e2e/avaliacao-conceitual-disciplinas-aluno-sem-serie.spec.js`

### CT-02 (não verificado): escolher na tela o aluno que não tem série na turma

- **Dado que** a turma tem um aluno na lista do formulário cuja enturmação não alcança nenhuma série
  da turma
- **Quando** a pessoa o escolhe no campo Aluno
- **Então** a tabela fica com o aviso de nenhuma disciplina e o alerta de erro da busca de
  disciplinas não aparece

Não verificado porque a base de demonstração não tem esse aluno: a lista do formulário só traz aluno
com série na turma, e esta etapa não cria dado. A regressão desse caminho fica coberta pelo CT-01,
que exercita o mesmo estado do lado da ação, e pelo spec de controller
`spec/controllers/disciplines_controller_spec.rb`, que reprova com a correção revertida.

**Detalhes Técnicos:**
- Campo: `#s2id_conceptual_exam_student_id` (select2 do Aluno)
- Aviso de erro esperado no defeito: `#flash-messages .alert-danger` com "Ocorreu um erro ao buscar
  as disciplinas da turma selecionada."
- Aviso de tabela vazia: `.no_item_found` com "Nenhuma disciplina"

## Autovalidação do roteiro

| Critério | CT |
| --- | --- |
| 2 de 2 critérios do pedido cobertos | CT-01 (ação devolve lista vazia), CT-02 (a tela não mostra o erro) |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O caminho de tela não é alcançável com os dados da base | CT-02 entra como não verificado, com o CT-01 cobrindo o mesmo estado pelo endpoint | varredura de todas as turmas do banco da base: nenhum aluno da lista sem `classrooms_grades`; `app/services/student_enrollments_list.rb` lista só aluno entrelaçado à série |
| O aluno da turma também responde lista vazia na etapa | O controle positivo do CT-01 assere status e formato da lista, não conteúdo | `GET /disciplinas` para aluno da turma responde `200` com `[]` por não haver disciplina da série na etapa |
| A rota de regra de avaliação estoura para o aluno sem série | Fora do escopo: as capturas a respondem com `null` e o spec não a usa | `app/controllers/exam_rules_controller.rb:9` chama `classrooms_grade` em `nil` |
