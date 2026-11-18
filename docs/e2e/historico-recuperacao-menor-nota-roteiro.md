# Roteiro E2E: histórico da recuperação da menor nota

## Contexto

O formulário de edição da recuperação da menor nota mostra o botão "Histórico" quando o lançamento
já está salvo (`app/views/avaliation_recovery_lowest_notes/_form.html.erb`).
O botão leva para a rota `history` do recurso, que o `concerns: :history` de `config/routes.rb`
declara.

A view é a genérica `app/views/application/history.html.erb`, que lê o registro pelo helper
`resource`.
O helper resolve a variável de instância pelo nome singular do controller, e por isso espera
`@avaliation_recovery_lowest_note`.
Sem a action `history`, o Rails renderiza o template pelo render implícito, sem rodar código nenhum,
a variável nunca é atribuída e a página estoura no primeiro `resource.all_audits`.
O rastro é o do fault relatado: `undefined method 'all_audits' for nil:NilClass`.

O contrato: clicar em "Histórico" num lançamento salvo abre a página de histórico, com a tabela das
alterações registradas na auditoria do próprio lançamento.

Oráculo: o status e o conteúdo da resposta da página de histórico.
Sem a action, a resposta é a página de exceção (500) com "NoMethodError" no corpo; com a action, a
mesma URL devolve 200 e a tabela `#history`, cujo primeiro registro é a criação do lançamento.
A página de exceção só aparece no modo de desenvolvimento, que é o do app do run: fora dele o
`rescue_from Exception` do `ApplicationController` captura a exceção e a navegação termina na raiz
com o aviso de erro, e o oráculo continua o mesmo porque a tabela do histórico não aparece em
nenhum dos dois.
A URL é a mesma com e sem a action, então o oráculo é o status e o que a página renderiza, não o endereço.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Perfil com professor, turma e disciplina correntes; sem eles o `before_action` do controller
  redireciona para a tela inicial e o roteiro mede a coisa errada
- Um lançamento salvo: o botão "Histórico" só aparece para registro persistido.
  A base de demonstração não tem nenhuma recuperação da menor nota, e a listagem da tela está
  vazia, então o roteiro cria o lançamento pela própria tela de novo lançamento, como o usuário
  faria, e o exclui no fim para a listagem voltar a ficar vazia como estava
- Uma etapa do calendário da turma que contenha a data corrente do app, com notas lançadas para a
  turma e a disciplina nela: é o que monta a lista de alunos do formulário.
  A etapa e a data são lidas da própria tela em vez de fixadas no spec

## Cenários

### Caminho do defeito

#### CT-01: o botão "Histórico" da edição abre o histórico do lançamento

- **Dado que** existe um lançamento salvo da recuperação da menor nota para a turma e a disciplina
  do perfil, e o usuário abre a edição dele
- **Quando** clica no botão "Histórico" do rodapé do formulário
- **Então** a página de histórico abre com status 200 e a tabela das alterações, e não a página de
  exceção

Oráculo: o status da resposta da navegação e o conteúdo da página.
O caso que reproduz o defeito é o registro salvo: a tabela `#history` começa pela ação "Criação",
que a auditoria do lançamento grava no momento em que ele é salvo.
A página de exceção do Rails não tem a tabela nem o título da tela, e o corpo dela cita
`NoMethodError`, o que a asserção também recusa.

**Detalhes Técnicos:**
- URL da edição: `/diario-de-recuperacoes-de-avaliacoes-da-menor-nota/<id>/editar`
- URL do histórico: `/diario-de-recuperacoes-de-avaliacoes-da-menor-nota/<id>/historico`
- Seletor do link: `getByRole('link', { name: 'Histórico' })`, que casa com o
  `link_to t('views.form.history')` do rodapé do formulário
- Seletor da tabela: `table#history`, do template compartilhado de histórico
- Asserções: status 200 da resposta, `table#history` visível, o texto "Criação" dentro dela e
  ausência de "NoMethodError" no corpo

#### CT-02: o histórico abre também pelo endereço direto

- **Dado que** o lançamento do cenário anterior continua salvo
- **Quando** o usuário abre a URL do histórico direto (recarregar a página, ou um endereço salvo)
- **Então** a mesma página carrega com status 200 e a tabela das alterações

Oráculo: o status e o conteúdo da navegação direta.
É a mesma action por outro caminho, e é o que separa "o botão funciona" de "a rota responde".

**Detalhes Técnicos:**
- URL: `/diario-de-recuperacoes-de-avaliacoes-da-menor-nota/<id>/historico`
- Asserções: status 200, `table#history` visível e o texto "Criação" dentro dela

## Autovalidação do roteiro

- Critérios cobertos: 1 de 1 (o botão "Histórico" de um lançamento salvo abre o histórico do
  registro, e não a página de erro). A ausência de fault no monitoramento não é observável pela
  tela e fica coberta pelo spec de controller do card.
- Cenários com rastreio: 2 de 2 (CT-01 rastreia o critério pelo caminho do botão; CT-02 rastreia o
  mesmo critério pela rota, que é o que a action nova atende).
- Cenários não verificáveis: nenhum. Os dois cenários foram navegados no app do run.
- Prova de que o spec pega a regressão: com a action revertida na árvore de trabalho, CT-01 falha
  com status 500 no lugar de 200, e CT-02 nem roda (o modo serial interrompe o describe).
  Com a action de volta, os dois passam.

| Achado | Decisão | Evidência |
|---|---|---|
| O spec precisa de um lançamento salvo e a base de demonstração não tem nenhum | O spec cria o lançamento pela tela de novo lançamento e exclui o que criou no fim, pela própria tela, para a listagem voltar a ficar vazia | `select count(*) from avaliation_recovery_lowest_notes` = 0 antes e depois da execução; `app/views/avaliation_recovery_lowest_notes/_form.html.erb:109` |
| A etapa e a data não podem ser fixas: a lista de etapas vem do calendário da turma do perfil, e o campo de data só aceita uma data dentro da etapa escolhida | O spec lê as etapas do próprio campo e escolhe a que contém a data corrente do app | `handleFetchStepByClassroomSuccess` em `app/assets/javascripts/views/avaliation_recovery_lowest_notes/form.js` |
| A lista de alunos depende de a turma ter notas lançadas na etapa | Sem alunos o cenário não tem como salvar, e o spec pula com o motivo em vez de reprovar por um dado que a automação não cria | mensagem "A turma selecionada não possui notas lançadas nesta etapa." em `checkPersistedDailyNote` |
| O primeiro aluno da recuperação pode vir com o campo de nota somente leitura, e uma asserção no primeiro campo da tabela mediria o campo errado | O spec preenche o primeiro campo que aceita nota e confere o valor no mesmo campo | `app/views/avaliation_recovery_lowest_notes/_student_fields.html.erb` |
| O histórico só lista as auditorias do próprio lançamento (data e etapa), não as notas dos alunos, que são auditadas no registro do aluno | O oráculo é a criação do lançamento, e não a lista de notas | `app/models/avaliation_recovery_lowest_note.rb:8` e `app/models/recovery_diary_record_student.rb:5` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Ausência de fault no monitoramento | Não é observável pela tela |
| Histórico de um lançamento com alteração depois da criação | Exigiria uma edição do lançamento em dado de demonstração; o template é o mesmo, e a criação já prova a tabela |
| Alcance da turma do professor na rota de histórico | É o mesmo comportamento de `edit` e `update` da tela, e endurecer as quatro telas de recuperação é mudança própria |
