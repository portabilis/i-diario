# Roteiro E2E: buscas de notas sobrepostas na nova nota de transferência

## Contexto

A tela de nova nota de transferência busca as notas do aluno a cada troca de etapa, disciplina, data e aluno.
Cada busca é uma cadeia de duas requisições: primeiro a verificação de nota de transferência já existente (`existing_transfer_note`) e, quando não existe, a busca das notas da turma anterior (`old_notes`) e das notas da turma atual (`notas-atuais`).
Com duas buscas sobrepostas, a tabela é limpa pela busca mais nova e a resposta da mais antiga chega depois: sem guarda de sequência as linhas são acrescentadas de novo, cada avaliação aparece duas vezes e o envio leva o mesmo par (daily_note_id, student_id) duas vezes.
O índice único de `daily_note_students` recusa o segundo par e a gravação falha com a mensagem genérica de erro ao salvar.

O contrato: a tabela "Notas de aluno na turma atual" mostra cada avaliação da etapa uma vez, e o formulário envia um `daily_note_id` por avaliação, qualquer que seja a ordem em que as respostas das buscas cheguem.

Oráculo: as linhas de `#current-notes-rows` e os inputs ocultos de `daily_note_id` que o formulário enviaria, comparados com as avaliações que o servidor devolve para a mesma turma, disciplina, etapa, aluno e data.
Sem o conserto, a resposta da busca antiga acrescenta as linhas e o envio leva `daily_note_id` repetido (oito linhas e quatro `daily_note_id` distintos, com quatro repetidos, na base do run); com o conserto, cada avaliação aparece uma vez só.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Perfil com turma e disciplina correntes: sem elas o formulário de novo registro redireciona para a tela inicial
- Etapa da turma com avaliações lançadas para a disciplina do perfil, e aluno matriculado na turma: a própria automação escolhe a última etapa da lista e a data do fim dela, e pula o cenário com a mensagem quando a base do run não tem esse dado
- Aluno escolhido sem nota de transferência na etapa: com nota, a tela mostra o aviso e não carrega as notas, e o cenário não teria o que medir

## Cenários

### Caso feliz

#### CT-01: a tabela da turma atual mostra cada avaliação da etapa uma vez

- **Dado que** o usuário abre a nova nota de transferência e escolhe a etapa, a data e o aluno
- **Quando** a busca das notas da turma atual responde
- **Então** a tabela mostra uma linha por avaliação da etapa, sem repetir nenhuma, e o formulário envia um `daily_note_id` por avaliação

Oráculo: as linhas de `#current-notes-rows` e os valores de `daily_note_id` do `FormData` do formulário, iguais à lista de avaliações que o endpoint `notas-atuais` devolve para os mesmos parâmetros.
Um envio com `daily_note_id` repetido é exatamente o que o índice único recusa.

**Detalhes Técnicos:**
- URL: `/notas-de-transferencia/novo`
- Seletores: `form.smart-form`, `#s2id_transfer_note_step_id a.select2-choice` e `#select2-drop .select2-results li`, `#transfer_note_recorded_at`, `#s2id_transfer_note_student_id a.select2-choice`, `#current-notes-rows tr`, `#transfer_note_already_exists_alert`
- Espera: o formulário visível (`toBeVisible`, `timeout: 15000`) e a contagem de linhas (`toHaveCount`, que reconsulta até casar)
- Asserção: os `daily_note_id` do formulário iguais, na ordem, aos das avaliações devolvidas pelo servidor

### Defeito

#### CT-02: a resposta de uma busca já substituída não repete as avaliações na tabela

- **Dado que** a busca das notas da turma atual de um aluno está em voo
- **Quando** uma segunda busca é disparada e a resposta da primeira chega só depois dela
- **Então** a tabela continua com as avaliações da busca mais nova, uma vez cada, e o envio continua com um `daily_note_id` por avaliação

Oráculo: a contagem de linhas de `#current-notes-rows` e os `daily_note_id` do `FormData` antes e depois de a resposta antiga ser processada.
Sem a guarda de sequência, a resposta antiga acrescenta as linhas da etapa de novo e a contagem dobra (oito linhas para quatro avaliações na base do run).

**Detalhes Técnicos:**
- O retorno da primeira busca é retido na própria página: o `$.ajax` da tela é embrulhado antes da escolha do aluno, e o `success` da primeira requisição de `notas-atuais` fica guardado até o teste liberar
- A segunda busca é disparada por `change` no campo de aluno, que é como a própria tela refaz a busca ao carregar a etapa e a disciplina (`handleFetchStepByClassroomSuccess` e `handleFetchDisciplinesSuccess` disparam `change` por código); reescolher o aluno já selecionado no select2 não dispara `change`
- Espera: a resposta antiga recebida antes de a segunda busca ser disparada (`expect.poll` sobre a marca deixada pelo embrulho), e a contagem de linhas depois de cada passo
- Asserção: a contagem de linhas igual nos dois lados, e os `daily_note_id` do formulário sem repetição depois da liberação
- O cenário não envia o formulário: a gravação criaria nota de transferência na base do run e a segunda execução encontraria o aviso de registro existente; o que o envio levaria é lido do próprio `FormData`

## Autovalidação do roteiro

- Critérios cobertos: 2 de 2 (a tabela mostra cada avaliação uma vez; o envio leva um `daily_note_id` por avaliação).
- Cenários com automação: 2 de 2 (`spec/e2e/notas-de-transferencia-buscas-sobrepostas.spec.js`).
- Cenários não verificáveis na base do run: 0.

| Achado | Decisão | Evidência |
|---|---|---|
| O defeito depende de duas buscas sobrepostas, e a tela local responde rápido demais para produzir isso por clique | A automação segura o retorno da busca mais antiga e o executa depois da mais nova, que é a ordem que a rede lenta produz | `app/assets/javascripts/views/transfer_notes/form.js` (`refreshStudentNotes` e `fetchStudentCurrentNotes`) |
| O endpoint `notas-atuais` devolve corpo vazio, e não JSON, quando o aluno não vem nos parâmetros | A expectativa é calculada depois da escolha do aluno, com o `student_id` nos parâmetros | `app/controllers/transfer_notes_controller.rb` (`current_notes` sai antes do `render` sem `student_id`) |
| Reescolher o aluno já selecionado no select2 não dispara `change` (medido: nenhuma requisição sai) | A segunda busca é disparada por `change` no campo de aluno, o mesmo evento que a tela emite por código ao carregar etapa e disciplina | `app/assets/javascripts/views/transfer_notes/form.js` (`handleFetchStepByClassroomSuccess` e `handleFetchDisciplinesSuccess`) |
| A data usada precisa ser dia com aluno matriculado e com todas as avaliações da etapa | A automação usa o fim da etapa, lido do rótulo da opção escolhida, e confere a lista de alunos na resposta do endpoint `/alunos`, pulando o cenário quando ela vem vazia | `#alunos` com `date=30/12/2026` devolve o aluno da turma na base do run |
| Mudar a data depois de escolher o aluno esvazia a lista de alunos daquele dia e deixa o campo de aluno sem rótulo, com o valor da escolha anterior | O cenário escolhe a data antes do aluno e não a troca depois; o segundo disparo é o `change` do próprio campo de aluno | `handleFetchStudentsSuccess` em `app/assets/javascripts/views/transfer_notes/form.js` e o achado registrado em pendência |
