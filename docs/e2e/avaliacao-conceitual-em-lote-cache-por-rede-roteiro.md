# Roteiro E2E: separação por rede e por turma no cache da avaliação conceitual em lote

## Contexto

A tela de avaliação conceitual em lote guarda em `Rails.cache` duas coisas que ela calcula a
partir da turma do perfil:

- a lista de enturmações da etapa, lida por `student_enrollments`
  (`app/controllers/conceptual_exams_in_batchs_controller.rb:240`), que alimenta o formulário de
  valores da action `create` e o status da listagem;
- o status de cada etapa da listagem, lido por `conceptual_exams_status`
  (`app/controllers/conceptual_exams_in_batchs_controller.rb:311`).

A chave da lista de enturmações passa a ser um array com o prefixo, o id da rede, o id da turma, a
disciplina do perfil, o turno e as datas da etapa, e a chave do status passa a sair de
`ConceptualExamsInBatchs::Base#status_cache_key`
(`app/services/conceptual_exams_in_batchs/base.rb:36`), que a leitura do controller e a exclusão
de `ConceptualExamsInBatchs::CreateOrUpdateMultiple` montam no mesmo lugar
(`app/services/conceptual_exams_in_batchs/create_or_update_multiple.rb:68`).

O que a tela mostra quando as chaves colidem:

- duas turmas com a mesma descrição na mesma rede dividem a entrada por 10 minutos, e a segunda lê
  a lista de alunos da primeira no formulário de valores;
- duas redes com os mesmos ids de turma e de professor dividem a entrada do status por 30 minutos,
  e a listagem da segunda mostra o status calculado para a primeira;
- o professor que troca de disciplina na mesma turma lê, por 10 minutos, a lista de alunos da
  disciplina anterior.

Com os dados certos a tela renderiza exatamente o mesmo: a mudança é só de chave de cache, e
nenhuma view, script de tela ou estilo foi tocado.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração.
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Turma e disciplina correntes no perfil, com professor corrente.
- Um vínculo de professor com a turma do perfil em `teacher_discipline_classrooms` com
  `allow_absence_by_discipline` maior que zero: sem ele, `require_specific_teacher` fecha o
  controller inteiro, como a seção "Não verificável na base de demonstração" registra.
- Para o CT-01, duas turmas da mesma rede com a mesma descrição, enturmadas na mesma etapa.
- Para o CT-02, duas redes da instalação com o mesmo id de turma e o mesmo id de professor.
- Para o CT-03, um professor com duas disciplinas na mesma turma, com alunos diferentes em cada
  uma.

## Cenários

### CT-01: a turma homônima não herda as enturmações da etapa

- **Dado que** a turma A abriu o lançamento da etapa e guardou a lista de alunos em cache
- **Quando** a turma B, com a mesma descrição, abre o lançamento da mesma etapa, dentro dos 10
  minutos da entrada
- **Então** o formulário de valores mostra os alunos da turma B

Oráculo: as linhas de aluno de `#conceptual_exam_values_table`, que trazem o nome do aluno.
Com o id da turma na chave, cada turma monta o próprio formulário; sem ele, a turma B herda os
alunos da turma A e o lançamento é montado para aluno de outra turma.

**Detalhes Técnicos:**
- Lançamento: `POST /diario-de-avaliacoes-conceituais-em-lote` com
  `conceptual_exam[classroom_id]`, `conceptual_exam[step_id]` e `conceptual_exam[recorded_at]`,
  que renderiza `form.smart-form.conceptual_exam` com `#conceptual_exam_values_table`
- Asserção: o nome de cada aluno da tabela pertence à turma B, conferido contra
  `student_enrollments` da turma B

### CT-02: a outra rede não herda o status da listagem

- **Dado que** a rede A abriu a listagem do lote e guardou o status da etapa em cache
- **Quando** a rede B, com o mesmo id de turma e o mesmo id de professor, abre a listagem dentro
  dos 30 minutos da entrada
- **Então** a coluna de status mostra o status calculado para a rede B

Oráculo: o texto de `#resources-tbody td span` na coluna de status (`Completo` ou `Incompleto`,
por `ConceptualExamStatus`).
Com o id da rede na chave, cada rede calcula o próprio status; sem ele, a rede B mostra o status
da rede A, que descreve lançamentos que ela não vê.

**Detalhes Técnicos:**
- Listagem: `GET /diario-de-avaliacoes-conceituais-em-lote`, com a tabela `#resources` e as linhas
  de `#resources-tbody`
- Asserção: o texto do status de cada etapa bate com o que os lançamentos da rede B produzem, e
  não com o da rede A

### CT-03: a outra disciplina da mesma turma não herda as enturmações

- **Dado que** o professor abriu o lançamento da etapa pela disciplina A da turma e guardou a
  lista de alunos em cache
- **Quando** o mesmo professor abre o lançamento da mesma etapa pela disciplina B da turma, dentro
  dos 10 minutos da entrada
- **Então** o formulário de valores mostra os alunos enturmados na disciplina B

Oráculo: as linhas de aluno de `#conceptual_exam_values_table`.
Com a disciplina do perfil na chave, a troca de disciplina recalcula a lista; sem ela, o
lançamento da disciplina B é montado para os alunos da disciplina A.

**Detalhes Técnicos:**
- Lançamento: o mesmo do CT-01, com a disciplina do perfil trocada entre as duas aberturas
- Asserção: os alunos da tabela são os de `StudentEnrollmentsList` com a disciplina do perfil
  corrente

## Não verificável na base de demonstração

Os três cenários dependem de uma tela que a base de demonstração não abre para a única sessão que
o ambiente tem.

`require_specific_teacher` (`app/controllers/conceptual_exams_in_batchs_controller.rb:360`) roda
em todas as ações do controller e devolve para a tela inicial quando
`teacher_discipline_classrooms.allow_absence_by_discipline` do vínculo do professor corrente com a
turma do perfil é zero. O banco do tenant do run responde:

- `select count(*) from teacher_discipline_classrooms where allow_absence_by_discipline >= 1`
  devolve `0`, com 738 vínculos na tabela;
- o usuário do E2E é administrador, sem `teacher_id`, com turma corrente e disciplina corrente no
  perfil.

Na navegação, a listagem, o formulário e o endpoint de etapas do lote respondem com a tela inicial
e o flash "Este recurso foi desenvolvido apenas para professores de áreas especificas":

- `GET /diario-de-avaliacoes-conceituais-em-lote` termina em `/`;
- `GET /diario-de-avaliacoes-conceituais-em-lote/novo` termina em `/`;
- `GET /diario-de-avaliacoes-conceituais-em-lote/get_steps?classroom_id=<turma do perfil>` termina
  em `/`.

Sem a tela, não há par antes x depois a capturar. O dado do CT-01 existe na base: há 31 descrições
de turma repetidas dentro da mesma unidade, em anos letivos diferentes, que é o caso que a chave
antiga, feita só da descrição, confundia. O que falta é a tela, e as outras duas colisões exigem
duas redes com os mesmos ids, que a instalação do run não tem, ou a troca de disciplina do perfil,
que é escrita na base de demonstração e o fluxo do E2E não faz.

O que fica coberto pelos specs de controller
(`spec/controllers/conceptual_exams_in_batchs_controller_spec.rb`), com `MemoryStore` e uma
segunda rede montada na mão:

- `#student_enrollments`: turma homônima (`:380`), outra disciplina da mesma turma (`:388`) e
  outra rede com o mesmo id de turma (`:397`);
- `#conceptual_exams_status`: outra rede com o mesmo id de turma e de professor (`:416`);
- a exclusão do status depois do "Salvar" limpa só a chave da rede do pedido (`:579`).

## Autovalidação do roteiro

- Critérios cobertos por cenário escrito: 3 de 3 (CT-01 para a turma, CT-02 para a rede, CT-03
  para a disciplina do perfil).
- Cenários com rastreio a um critério: 3 de 3.
- Cenários verificáveis na base de demonstração: 0 de 3. Os três travaram no mesmo ponto,
  `require_specific_teacher`, com o motivo da seção anterior.
- Cenários não verificáveis: 3 de 3, declarados com o motivo.

| Achado | Decisão | Evidência |
|---|---|---|
| A tela do lote não abre na base de demonstração | Os três cenários entram como não verificáveis na tela, sem spec de Playwright: o fluxo da tela já está no spec de `lancamento-conceitual-em-lote-alcance-da-turma`, que pula pela mesma mensagem | `select count(*) from teacher_discipline_classrooms where allow_absence_by_discipline >= 1` devolve `0`; flash "Este recurso foi desenvolvido apenas para professores de áreas especificas" nas três rotas do lote |
| Com os dados certos a tela renderiza o mesmo | Sem par antes x depois: a mudança é de chave de cache, e nenhuma view, script de tela ou estilo está no diff | `git diff` do card toca só o controller, dois services do lote e o spec de controller |
| O CT-01 tem o dado, e os outros dois não | Os três ficam declarados e cobertos pelo spec de controller, e nenhum dado é criado no banco | `select unity_id, description from classrooms group by 1, 2 having count(*) > 1` devolve 31 linhas no tenant do run; a segunda rede é `build(:entity)` no spec |
