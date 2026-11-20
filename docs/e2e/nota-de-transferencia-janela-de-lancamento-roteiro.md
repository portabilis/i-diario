# Roteiro E2E: nota de transferência com etapa fora da janela de lançamento

## Contexto

A tela de nova nota de transferência (`/notas-de-transferencia/novo`) carrega as notas do aluno na turma atual a cada troca de turma, disciplina, etapa, data e aluno.
O carregamento é o endpoint `GET /notas-de-transferencia/notas-atuais.json` (`TransferNotesController#current_notes`), que percorre as avaliações da etapa até a data escolhida e busca a nota do dia de cada uma, criando-a quando ela ainda não existe (`DailyNote.find_or_create_by!`).

A nota do dia valida a janela de lançamento da etapa (`DailyNote#avaliation_test_date_must_be_valid_posting_date` por `PostingDateChecker`) e recusa avaliação futura (`DailyNote#avaliation_date_must_be_less_than_or_equal_to_today`).
Quando uma dessas validações reprova, a criação levanta `ActiveRecord::RecordInvalid`.
O endpoint responde 422 com a mensagem da validação no corpo (`{ error: ... }`), e a tela já exibe `xhr.responseJSON.error` no alerta (`handlefetchStudentCurrentNotesError` em `app/assets/javascripts/views/transfer_notes/form.js`).
Sem esse tratamento a exceção sobe para o `rescue_from Exception` do `ApplicationController` (`error_generic`, em `app/controllers/application_controller.rb`): ela vai para o Honeybadger e a requisição termina em redirecionamento para a raiz, sem a mensagem de validação na tela.

Telas envolvidas:

- **Nova nota de transferência** (`/notas-de-transferencia/novo`), view `app/views/transfer_notes/_form.html.erb` e JS `app/assets/javascripts/views/transfer_notes/form.js`.
- **Endpoint JSON** `GET /notas-de-transferencia/notas-atuais.json`.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run.
- Sessão autenticada em `spec/e2e/.auth/user.json`.
- O perfil precisa de turma, disciplina e etapa no ano letivo, com um professor assumido e um aluno matriculado na data do lançamento.
- A base demo do run atende: turma `6º Ano 1 - M`, disciplina Ciências, professor assumido pelo perfil, etapa `2º Trimestre (06/02/2026 a 30/06/2026)` com a janela de lançamento encerrada em relação à data do run, e o aluno matriculado no fim dessa etapa.
- O cenário da mensagem de validação exige um perfil que não contorne a janela de lançamento e uma avaliação da etapa sem nota do dia, como descreve o CT-07.

## Cenários

### CT-06: A tela carrega as notas da etapa com a janela de lançamento encerrada

- **Dado que** o usuário escolheu turma, disciplina, a etapa cuja janela de lançamento já encerrou, a data de término dela e um aluno matriculado nessa data
- **Quando** a tela busca as notas do aluno na turma atual
- **Então** o endpoint responde 200 e a tabela "Notas de aluno na turma atual" lista exatamente as avaliações que o servidor devolveu, sem alerta de erro

**Detalhes Técnicos:**

- Caminho: `/notas-de-transferencia/novo`
- A etapa é a última da lista cuja data de término, lida na própria descrição (`2º Trimestre (06/02/2026 a 30/06/2026)`), já passou; a data digitada é essa data de término
- Etapa, aluno e data são escolhidos como em `spec/e2e/notas-de-transferencia-buscas-sobrepostas.spec.js`: select2 em `#s2id_transfer_note_step_id` e `#s2id_transfer_note_student_id`, opções em `#select2-drop .select2-results li`, e a data pelo teclado com `Tab` no fim para disparar o `change`
- Oráculo: o status e o corpo da resposta de `GET /notas-de-transferencia/notas-atuais.json` capturada pela própria página, e a primeira célula de cada linha de `#current-notes-rows tr` igual a `avaliation.description_to_teacher`
- O `#flash-messages` não pode conter `Ocorreu um erro ao buscar as notas do aluno na turma atual.`, que é a mensagem genérica que a tela mostra quando a resposta não traz `error`
- O endpoint cria a nota do dia das avaliações que ainda não a têm, então esse cenário escreve na base do run; rodar de novo encontra a nota já criada e o resultado é o mesmo

### CT-07: A tela mostra a mensagem da validação quando a nota do dia não pode ser criada

- **Dado que** a etapa escolhida tem a janela de lançamento encerrada, ou a avaliação da etapa é posterior à data de hoje, e a avaliação ainda não tem nota do dia
- **Quando** a tela busca as notas do aluno na turma atual
- **Então** o endpoint responde 422 com `error` igual a `Não é possível alterar registros fora das datas de lançamento da etapa` e a tela mostra essa mensagem no alerta, em vez de a requisição terminar em redirecionamento, sem mensagem

**Detalhes Técnicos:**

- Caminho: `/notas-de-transferencia/novo`, com os mesmos passos do CT-06
- Oráculo: o status 422 e o campo `error` da resposta de `notas-atuais`, e o texto da mensagem em `#flash-messages`
- Sem o conserto a exceção sobe para o `error_generic` do `ApplicationController`, o corpo não tem `error` e a tela fica sem a mensagem de validação
- **Não verificado na tela:** o perfil da sessão do run é administrador, e `PostingDateChecker#check` libera a janela de lançamento para quem tem a permissão de lançar sem restrição (`User#can_change?` devolve verdadeiro para usuário administrador); a outra validação que grava o erro em `:avaliation` só reprova com avaliação posterior a hoje, e a base demo não tem avaliação futura sem nota do dia
- O spec marca este CT como `test.fixme`, com o motivo; o caminho do servidor está coberto por `spec/controllers/transfer_notes_controller_spec.rb`

## Autovalidação do roteiro

Cobertura: 2 `CT`, ambos rastreando um critério do pedido.
Verificados na tela: 1 (`CT-06`).
Não verificados: 1 (`CT-07`).

| Critério | `CT` que exercita |
| --- | --- |
| A tela mostra as notas do aluno na etapa escolhida, sem página de erro | CT-06 |
| A tela mostra a mensagem de que a etapa está fora da janela de lançamento, em vez de a requisição terminar sem mensagem | CT-07 |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O critério da mensagem exige que a criação da nota do dia reprove, e o perfil administrador da sessão do run contorna a janela de lançamento | `CT-07` entra como não verificado, com `test.fixme` e o motivo no próprio spec; a prova do servidor fica no spec do controller | `app/services/posting_date_checker.rb` (`return true if User.current.can_change?(...)`) e `app/models/user.rb` (`can_change?` devolve verdadeiro para administrador) |
| Não há, na base do run, avaliação posterior a hoje sem nota do dia | `CT-07` não pode ser reproduzido pela outra validação que grava o erro em `:avaliation` | Consulta em `avaliations` da base demo: nenhuma linha com `test_date > current_date` e sem `daily_notes` |
| A base poderia mudar e o `CT-06` perder a etapa com a janela encerrada | O spec reprova com mensagem própria quando não encontra etapa encerrada, em vez de pular: a base é fixa e o pulo esconderia o defeito | Descrições das etapas da turma do perfil, lidas no `select2` da tela |
| O endpoint cria `DailyNote` num `GET` | O `CT-06` usa o cenário que já grava, e o roteiro diz que ele escreve na base; a criação sob demanda segue fora do escopo desta correção | `TransferNotesController#current_notes` (`DailyNote.find_or_create_by!`) |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| A regra da janela de lançamento em si (quem pode lançar fora dela) | Coberta em `spec/models/daily_note_spec.rb` e `spec/services/posting_date_checker_spec.rb`; o roteiro só observa o efeito na tela |
| A gravação da nota de transferência depois da mensagem | O roteiro não envia o formulário; a gravação é coberta em `spec/controllers/transfer_notes_controller_spec.rb` |
