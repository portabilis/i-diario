# Roteiro E2E: Exclusão em lote dos conceitos da disciplina

## Contexto

A tela "Diário de avaliações conceituais em lote" (`/diario-de-avaliacoes-conceituais-em-lote`, action `index` de
`ConceptualExamsInBatchsController`) lista uma linha por turma e etapa em que a turma tem lançamento de avaliação
conceitual, e cada linha oferece os botões "Editar" e "Excluir".
Os dois agem sobre a disciplina corrente do perfil.

O "Excluir" (`destroy_multiple`, `app/controllers/conceptual_exams_in_batchs_controller.rb:142-156`) chama
`ConceptualExamsInBatchs::DestroyMultiple`, que percorre os lançamentos da turma na etapa e apaga o conceito da
disciplina corrente de cada um (`app/services/conceptual_exams_in_batchs/destroy_multiple.rb`).
O lançamento que fica sem nenhum conceito de nenhuma disciplina é apagado junto.
O lançamento que ainda guarda conceito de outra disciplina continua de pé, porque o conceito de outra disciplina não
é do professor que está excluindo.

O retorno da listagem é o que o professor vê do resultado:

- o aviso "Não havia conceitos desta disciplina para excluir nesta etapa." quando a etapa não tinha nenhum conceito
  da disciplina corrente (`config/locales/views/conceptual_exams_in_batchs.yml:8`);
- a mensagem de sucesso "Avaliações conceituais foram excluídas com sucesso!" quando algo foi excluído;
- a mensagem de erro quando a exclusão não pôde ser feita.

O critério de aceite da issue: o "Excluir" de uma etapa em que algum lançamento da turma não tem conceito da
disciplina conclui sem erro e apaga só o que é da disciplina do professor.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração.
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Perfil com professor, turma e disciplina correntes, e com a permissão de alterar avaliações conceituais
  (`current_user.can_change?(:conceptual_exams)`), senão os botões da linha não renderizam.
- Vínculo do professor com a turma com lançamento de faltas por componente
  (`teacher_discipline_classrooms.allow_absence_by_discipline` diferente de zero), senão `require_specific_teacher`
  devolve para a tela inicial com "Este recurso foi desenvolvido apenas para professores de areas especificas"
  (`app/controllers/conceptual_exams_in_batchs_controller.rb:351-357`).
- Para o CT-04: etapa da turma do perfil com pelo menos um lançamento e **nenhum** conceito da disciplina corrente,
  e com conceito de outra disciplina, que é o que mantém a etapa na listagem.
- Para o CT-05: etapa com conceito da disciplina corrente e, no mesmo lançamento, conceito de outra disciplina.

## Cenários

### Caminho do defeito

#### CT-04: "Excluir" na etapa sem conceito da disciplina avisa e não exclui nada

- **Dado que** a etapa listada não tem nenhum conceito da disciplina corrente, e tem conceito de outra disciplina
- **Quando** clica em "Excluir" na linha da etapa e aceita o diálogo de confirmação
- **Então** a listagem volta com o aviso "Não havia conceitos desta disciplina para excluir nesta etapa." e a etapa
  continua listada, com os conceitos das outras disciplinas intactos

Oráculo: a mensagem de retorno renderizada em `#flash-messages` e a própria linha da etapa na listagem.
Com o defeito, o clique responde com a página de exceção (`NoMethodError` em
`app/services/conceptual_exams_in_batchs/destroy_multiple.rb`, transação revertida) e não existe listagem para ler;
com o conserto, a listagem volta com o aviso e a linha continua lá.
A linha continua lá porque o lançamento que tem conceito de outra disciplina não é apagado; a exclusão só apaga o
lançamento que fica sem nenhum conceito.

**Detalhes Técnicos:**

- URL da listagem: `/diario-de-avaliacoes-conceituais-em-lote`
- Linha da etapa: `#resources-tbody tr` que contém o link "Editar"
- Botão: `a.btn-danger[title="Excluir"]`, link com `method: :delete` e `data-confirm`, então o diálogo nativo do
  navegador tem de ser aceito para o clique navegar
- Mensagem de retorno: `#flash-messages .alert-warning` com o texto de
  `conceptual_exams_in_batchs.messages.destroy_nothing`
- A listagem não distingue, na tela, a etapa sem conceito da disciplina da etapa com conceito parcial: o status é
  "Incompleto" nos dois casos, e só fica "Completo" quando todos os lançamentos da etapa têm o conceito preenchido na
  disciplina e todos os alunos têm lançamento, então o cenário só é seguro com o dado do pré-requisito garantido na base

#### CT-05: "Excluir" na etapa com conceito da disciplina mantém o lançamento de outra disciplina

- **Dado que** a etapa tem conceito da disciplina corrente e o mesmo lançamento tem conceito de outra disciplina
- **Quando** clica em "Excluir" na linha da etapa e aceita o diálogo de confirmação
- **Então** a listagem volta com "Avaliações conceituais foram excluídas com sucesso!" e a etapa continua listada,
  porque o lançamento que ficou com o conceito da outra disciplina continua existindo

Oráculo: a mensagem de retorno e a linha da etapa na listagem.
É o cenário em que o escopo da exclusão aparece: a linha continua listada porque o lançamento que guarda o conceito da
outra disciplina não é apagado.

**Detalhes Técnicos:**

- Mesmos seletores do CT-04; a mensagem de retorno é `#flash-messages .alert-success` com o texto de
  `conceptual_exams_in_batchs.messages.destroy_success`
- Este cenário apaga conceito de aluno na base em que roda: só é executável contra base descartável

## Onde os cenários estão escritos

Os dois cenários estão em
`spec/e2e/diario-de-avaliacoes-conceituais-em-lote-etapa-sem-disciplina.spec.js`, no mesmo arquivo dos cenários
CT-01 e CT-02 da listagem, pelos mesmos helpers de abertura da tela e de linha da etapa.
Os dois ficam em `test.fixme`, pelo motivo da seção seguinte.

## Autovalidação do roteiro

- Critérios do pedido: 2 de 2 cobertos por cenário.
  1. "o Excluir conclui sem erro quando algum lançamento da etapa não tem conceito da disciplina" rastreia em CT-04.
  2. "a exclusão apaga só o que é da disciplina do professor" rastreia em CT-05.
- Cenários com rastreio: 2 de 2.
- Cenários navegados: 0 de 2, pela restrição de dado descrita abaixo.
- Divergências contra o critério de aceite: nenhuma observada, e nenhuma pôde ser observada sem a tela.

| Achado | Decisão | Evidência |
|---|---|---|
| A listagem não abre no app deste run: nenhum dos 738 vínculos de professor com turma da base de demonstração tem `allow_absence_by_discipline` diferente de zero, e `require_specific_teacher` devolve para `/` | CT-04 e CT-05 ficam em `test.fixme`, com o motivo no arquivo | `app/controllers/conceptual_exams_in_batchs_controller.rb:351-357`; consulta `select allow_absence_by_discipline, count(*) from teacher_discipline_classrooms group by 1` devolve `0 / 738`; a navegação para `/diario-de-avaliacoes-conceituais-em-lote` terminou em `/` com o alerta "Este recurso foi desenvolvido apenas para professores de areas especificas" |
| O clique no "Excluir" é irreversível, e a listagem não distingue a etapa sem conceito da disciplina da etapa com conceito parcial (status "Incompleto" nos dois casos) | O CT-04 não pode decidir em tempo de execução se aquele é o caso em que a exclusão não apaga nada, então não roda em base que não seja descartável e verificada | `app/views/conceptual_exams_in_batchs/_resources.html.erb:11-14` e `app/services/conceptual_exams_in_batchs/destroy_multiple.rb` |
| O CT-05 apaga conceito de aluno por definição | Fora da automação em base compartilhada; o roteiro o mantém para o QA, que o executa em ambiente descartável | `app/services/conceptual_exams_in_batchs/destroy_multiple.rb:16-28` |

## Não verificado nesta fase

Nenhum dos dois cenários foi navegado.
O bloqueio é de dado, e não de código: a tela devolve para a tela inicial antes de renderizar a listagem, porque a
base de demonstração não tem nenhum vínculo de professor com turma que permita lançar faltas por componente.
Sem a listagem não há linha, e sem linha não há "Excluir" para clicar.
Criar esse vínculo no banco está fora do que a fase faz.

O defeito em si está coberto por teste automatizado na suíte RSpec, no service e no controller, que rodam no banco de
teste do worktree: `spec/services/conceptual_exams_in_batchs/destroy_multiple_spec.rb` e
`spec/controllers/conceptual_exams_in_batchs_controller_spec.rb`.
