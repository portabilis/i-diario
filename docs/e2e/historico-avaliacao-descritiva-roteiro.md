# Roteiro E2E: histórico da avaliação descritiva

## Contexto

O histórico de uma avaliação descritiva (`/avaliacoes-descritivas/:id/historico`) lista as auditorias do lançamento e dos pareceres de cada aluno (`DescriptiveExam#all_audits`, `app/views/descriptive_exams/history.html.erb:14`).
Cada auditoria de parecer é renderizada por `app/views/descriptive_exams/history/_update.html.erb`, que imprime o nome do aluno da linha.

`Student` declara `default_scope -> { kept }` (`app/models/student.rb:36`), então a associação `student` de um lançamento
(`app/models/descriptive_exam_student.rb:11`) devolve `nil` quando o aluno foi descartado depois do lançamento.
O nome impresso em cima de `nil` levanta `NoMethodError`, que vira `ActionView::Template::Error` e derruba o histórico inteiro em vez de mostrar a lista.

A leitura do aluno passou a ser feita por um caminho que ignora o descarte
(`DescriptiveExamStudent#student_including_discarded`), e o histórico abre com o nome do aluno descartado.

Telas envolvidas:

- **Registro do parecer**: `/avaliacoes-descritivas/:id/editar` (view `app/views/descriptive_exams/edit.html.erb`), alcançada em **Avaliações > Avaliações descritivas** e pela lista de avaliações do professor.
- **Histórico**: `/avaliacoes-descritivas/:id/historico` (view `app/views/descriptive_exams/history.html.erb`), alcançada pelo botão **Histórico** no rodapé da tela de registro e pela lista de avaliações.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run e sessão autenticada em `spec/e2e/.auth/user.json`.
- Uma avaliação descritiva de turma em que o professor do perfil lecione, com etapa cuja data de lançamento esteja aberta, e com pelo menos um parecer já gravado.

A base demo atende com a avaliação descritiva da turma `1° Ano 1 - V` (2025), de id 63: o professor do perfil é professor da turma,
a etapa 1 tem janela de lançamento aberta e a avaliação tem pareceres gravados para cinco alunos.
Os pareceres são identificados pelo próprio formulário (`descriptive_exam[students_attributes][N][id]` preenchido).

A escolha da avaliação não é indiferente: a `update` recusa o salvamento quando o professor do perfil não leciona na turma
(`app/models/concerns/teacher_relationable.rb:105`) e quando a etapa da avaliação não resolve pelo calendário da turma
(`app/models/concerns/stepable.rb:9`).

## Cenários

### Registrar um parecer e ler o histórico

#### CT-01: o histórico lista a alteração do parecer com o nome do aluno
- **Dado que** o professor abre o registro de pareceres de uma avaliação descritiva da turma dele
- **Quando** complementa o parecer de um aluno e salva
- **Então** o histórico da avaliação lista a alteração com o nome daquele aluno na coluna **Aluno**, com o parecer anterior e o novo

**Detalhes Técnicos:**
- Caminho: `/avaliacoes-descritivas/63/editar` > salvar > `/avaliacoes-descritivas/63/historico`
- O formulário viaja como `POST` com `_method=patch` no campo oculto: o browser não emite `PATCH`, e quem converte o método é o Rails
- A grade de pareceres é `tbody#students tr`, uma linha por aluno matriculado; o parecer é o `textarea#descriptive_exam_students_attributes_<N>_value`, escondido pelo Summernote, que edita o `.note-editor .note-editable` da mesma célula e sincroniza o `textarea` no `change` e no envio
- O texto digitado termina com um complemento único por execução: sem ele, um novo salvamento com o mesmo texto não muda o registro e não gera auditoria
- Depois do salvamento a tela não fica no registro: a `update` redireciona para o cadastro novo, que redireciona para a página inicial, porque a regra de avaliação da turma do perfil não permite descritiva (`app/controllers/descriptive_exams_controller.rb:69`).
  O spec navega para o histórico pelo endereço dele, sem depender do destino do redirecionamento
- Oráculo: o status da resposta do salvamento e a tabela `#history` renderizada.
  O salvamento respondido com `302` significa que a avaliação foi gravada; `200` é a tela de registro re-renderizada com erro de validação.
  A tabela `#history` precisa listar uma linha de alteração com o nome do aluno e o texto gravado nos valores anterior e novo

### Aluno descartado depois do lançamento

#### CT-02: o histórico mostra o nome do aluno descartado em vez de derrubar a tela
- **Dado que** a auditoria de um parecer é de um aluno que foi descartado depois do lançamento
- **Quando** o professor abre o histórico da avaliação
- **Então** o histórico abre e a linha da alteração mostra o nome do aluno descartado

**Detalhes Técnicos:**
- **Não verificável na tela deste ambiente.**
  O aluno é descartado somente pela sincronização com o i-Educar (`app/services/ieducar_synchronizers/students_synchronizer.rb:45`), que está desligada na base do run e não tem credencial de API.
  A base demo não tem nenhum aluno descartado, e nenhuma tela do app descarta aluno.
- Por isso o caso entra no spec como `test.fixme()`, com o motivo escrito.
  A cobertura do caminho do aluno descartado fica no spec de view (`spec/views/descriptive_exams/history/_update.html.erb_spec.rb`), que monta o cenário direto no banco de teste.

## Autovalidação do roteiro

Cobertura: os dois comportamentos que o card muda têm `CT`, mas o do aluno descartado (CT-02) não é verificável neste ambiente e entra como `test.fixme()`.
O critério "o histórico abre mesmo quando o aluno do registro não está mais ativo" tem `CT` (CT-02), e o critério "nenhum registro de auditoria pode impedir a leitura do histórico" é exercitado pelo caminho de leitura das duas telas no CT-01.

| Critério | `CT` que exercita |
| --- | --- |
| O histórico abre e lista as alterações de parecer com o nome do aluno | CT-01 |
| O histórico abre mesmo quando o aluno do registro não está mais ativo | CT-02 |
| Nenhum registro de auditoria impede a leitura do histórico | CT-01, CT-02 |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O cenário do aluno descartado não é alcançável pela tela: o descarte de aluno só acontece na sincronização com o i-Educar, e a base do run não tem aluno descartado | CT-02 marcado como não verificável, com `test.fixme()` no spec e o motivo escrito; o caminho fica coberto pelo spec de view | `app/services/ieducar_synchronizers/students_synchronizer.rb:45` |
| Salvar um parecer numa avaliação de ano anterior é recusado quando o professor não leciona na turma (`Turma não pertence ao professor`) ou quando a etapa não fecha com a avaliação (`Etapa não pode ficar em branco`) | O `CT` usa a avaliação da turma do professor do perfil, cuja etapa tem janela de lançamento aberta; a escolha está registrada nos pré-requisitos | `app/models/concerns/teacher_relationable.rb:105`, `app/models/concerns/stepable.rb:9` |
| Depois do salvamento a resposta não fica na tela de registro: a `update` redireciona para o cadastro novo, que redireciona para a página inicial, porque a regra de avaliação da turma do perfil não permite descritiva | O `CT` confere o status do salvamento e navega para o histórico pelo endereço dele, sem depender do destino do redirecionamento | `app/controllers/descriptive_exams_controller.rb:63`, `:310`, `:338` |
| O CT-01 passa com e sem o conserto: com aluno ativo, o caminho antigo (`record.auditable.student.name`) e o novo mostram o mesmo nome | Medido: com a linha do partial revertida para a da base, o CT-01 continua verde. Ele guarda a tela do histórico contra outra quebra que derrube o render, e não o defeito do aluno descartado; a prova do conserto fica no spec de view, que falha sem ele | `git diff` da linha 14 do partial revertido, com o CT-01 verde |
| A tela tem dois ramos: a tabela de alterações e o aviso "Nenhuma alteração realizada." | O ramo vazio não entra no roteiro: não é comportamento que o card muda, e a avaliação sem auditoria já renderiza o aviso antes da mudança | `app/views/descriptive_exams/history.html.erb:20-24` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Auditoria de exclusão do lançamento (`record.auditable` nulo) | O partial já ignora a linha quando o `auditable` não é um lançamento; a avaliação não é excluída por nenhuma tela |
