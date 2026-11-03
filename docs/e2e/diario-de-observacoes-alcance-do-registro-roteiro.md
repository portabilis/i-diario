# Roteiro E2E: alcance do registro no Diário de observações

## Contexto

O Pundit do projeto autoriza a feature da tela, não o registro: quem alcança o Diário de
observações alcançava qualquer registro dele.
`edit` e `update` chamavam `authorize`, mas sem policy própria a `ApplicationPolicy` só conferia a
feature; o `destroy` não chamava `authorize` nenhum.
Assim, um professor sem vínculo com a turma e a disciplina do registro abria, alterava e apagava o
registro de outro professor trocando o id na URL.

O card cria `ObservationDiaryRecordPolicy`, que exige a feature e o alcance sobre o registro
(`app/policies/observation_diary_record_policy.rb:7`): administrador alcança qualquer registro,
servidor os das turmas da unidade do papel atual e professor o próprio registro ou o da turma e a
disciplina em que tem vínculo ativo.
No controller, o `destroy` passa a autorizar (`app/controllers/observation_diary_records_controller.rb:101`)
e o `update` autoriza antes do `assign_attributes`
(`app/controllers/observation_diary_records_controller.rb:83`), para a policy ler a turma e a
disciplina gravadas, e não as que vêm nos params.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário do perfil precisa de turma corrente e de professor corrente: sem eles os
  `before_action` de `ObservationDiaryRecordsController` redirecionam para a tela inicial
- A base de demonstração precisa do diário de observações usado no cenário: 22/12/2025, turma 92,
  disciplina 6, professor 7 (id `29`)

## Cenários

### Não regressão

#### CT-01: o administrador abre a edição do diário de observações

- **Dado que** o administrador abre a edição de um diário de observações da base
- **Quando** a requisição chega em `edit`
- **Então** a tela é o formulário do registro, com a turma, a disciplina e a data que ficaram
  gravadas nele, e sem a mensagem de recusa do Pundit

Oráculo: o formulário do registro (`#observation_diary_records_form`) renderizado, com os valores
que a policy confere (`#observation_diary_record_classroom_id`,
`#observation_diary_record_discipline_id` e `#observation_diary_record_date`), e a ausência de
"Você não possui permissão para realizar esta ação." em `#flash-messages`.
A policy nova confere o alcance em `update?`, de onde `edit?` e `destroy?` vêm
(`app/policies/observation_diary_record_policy.rb:7` e `app/policies/application_policy.rb:31,59`):
se ela recusasse o administrador, ou estourasse ao ler o registro, a resposta seria o
redirecionamento para a raiz com o flash, que é o estado que este cenário reprova.

**Detalhes Técnicos:**
- URL: `/diario-de-observacoes/29/editar`
- Registro: `29`, o diário de 22/12/2025 da turma 92, disciplina 6, do professor 7
- Asserções: o formulário visível, turma e disciplina não vazias, data preenchida, recusa ausente,
  e, depois de `reload`, a mesma turma e a mesma disciplina

#### CT-02: o salvamento do diário de observações não é recusado para quem alcança o registro

- **Dado que** o administrador abre a edição do diário e envia o formulário com os valores que já
  estão nele
- **Quando** a requisição chega em `update`
- **Então** a resposta não é a raiz com a recusa do Pundit, e o registro continua com a turma e a
  disciplina dele

Oráculo: o destino da resposta do `POST` e o conteúdo da edição reaberta.
O `update` do card autoriza antes do `assign_attributes`
(`app/controllers/observation_diary_records_controller.rb:83`): com a recusa, a resposta é o
redirecionamento para a raiz com o flash do Pundit e o registro não é tocado; com a autorização, o
salvamento segue para as validações do model.
Na base de demonstração o salvamento para na validação de perfil (a turma do diário não é a turma
do perfil da sessão), e o registro volta para a tela de edição sem gravar nada, que é o que torna
o cenário não destrutivo.
Se o perfil passar a apontar para a turma do diário, o salvamento conclui e a resposta é a
listagem: as duas respostas passam nas asserções, e a recusa não passa em nenhuma.

**Detalhes Técnicos:**
- Envio: o `input[type="submit"][value="Salvar"]` do formulário, com `page.waitForNavigation()`
- Asserções: `pathname` diferente de `/`, recusa ausente em `#flash-messages`, e a edição reaberta
  com a mesma turma e a mesma disciplina

### Não verificável neste run

#### CT-03: o professor fora do alcance da turma e da disciplina é recusado ao editar, salvar e excluir

- **Dado que** um professor sem vínculo com a turma e a disciplina do registro tenta editar, salvar
  ou excluir o registro de outro professor
- **Quando** a requisição chega com o id de um registro fora do alcance dele
- **Então** a resposta é o redirecionamento para a tela inicial com "Você não possui permissão
  para realizar esta ação.", e o registro continua como estava

Não verificado: a recusa depende de um perfil sem o alcance, e a única sessão deste run é a de
administrador, que passa na policy antes de qualquer consulta
(`app/policies/observation_diary_record_policy.rb:14`).
A base de demonstração não tem login de professor com senha conhecida, e trocar o perfil pela tela
de alterar perfil grava na base compartilhada pela suíte: o `current_classroom_id` do perfil é
lido por outras telas, e a sessão do arquivo de autenticação vale para todos os specs.
A recusa fica coberta pelos exemplos de negação do spec de controller do card
(`spec/controllers/observation_diary_record_controller_spec.rb`).

## Autovalidação do roteiro

- Critérios cobertos: 2 de 4.
  O pedido tem quatro recusas (`edit`, `update` e `destroy` por id, mais a regra de alcance) e um
  caminho legítimo.
  CT-01 e CT-02 cobrem o caminho legítimo de quem tem alcance sobre o registro, que é o que a tela
  pode distinguir com a sessão disponível.
  As três recusas viram o CT-03, não verificável, com o motivo declarado.
- Cenários com rastreio: 3 de 3 (CT-01 e CT-02 rastreiam o caminho legítimo que a autorização nova
  não pode fechar; CT-03 rastreia a recusa por alcance).
- Cenários não verificáveis: 1 (CT-03).

| Achado | Decisão | Evidência |
|---|---|---|
| A listagem da tela é filtrada pela turma e pela disciplina do perfil (`@classrooms = [current_user_classroom]`), e a turma do perfil do run não tem diário de observações: a lista sai vazia e não dá o id do registro | O cenário abre a edição pelo id do diário, com o mesmo formulário que a lista abriria, e se pula quando o registro saiu da base (a edição devolve `404`) | `app/controllers/observation_diary_records_controller.rb:168-171` e `Exibindo 0 à 0 de 0 no total` em `/diario-de-observacoes` |
| Um registro inexistente devolve `404` na própria URL da edição, e a recusa do Pundit devolve a raiz com `200`: um guarda que olhasse só "o formulário apareceu" pularia o cenário justamente quando a policy recusasse quem tem alcance | O guarda do cenário olha o status da resposta (`404` pula), e a recusa cai nas asserções e reprova | `GET /diario-de-observacoes/999999/editar` responde `404`; com a policy forçada a negar, `GET /diario-de-observacoes/29/editar` termina em `/` com `200` |
| O salvamento do diário na base de demonstração não conclui: a turma gravada no registro não é a do perfil da sessão, e o model recusa com "não está selecionado no perfil" | CT-02 não depende de o salvamento concluir: ele reprova a recusa do Pundit e confere que o registro continua com a turma e a disciplina dele nos dois desfechos | `Por favor, verifique os campos obrigatórios e tente novamente.` e `Turma * não está selecionado no perfil` na resposta do `POST` |
| A tela de edição é a mesma com e sem a mudança do card para a sessão de administrador | O par antes x depois desta tela não é publicado: a diferença que o card traz só aparece para quem está fora do alcance, e essa sessão não existe no run (declarado como `sem captura`) | o spec do card passa na base e no código do card com a mesma tela |
| Os cenários não provam a correção, provam que ela não fecha o caminho legítimo | O `describe` e o comentário do arquivo dizem qual é o oráculo e que a recusa não é coberta aqui; a prova da correção é o spec de controller, que nega o professor sem vínculo, o servidor de outra unidade e o professor com vínculo só na turma | `spec/e2e/diario-de-observacoes-alcance-do-registro.spec.js:1-11` e o bloco `record reach` do spec de controller |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Recusa de professor sem vínculo, de professor com vínculo só na turma e de servidor de outra unidade | Dependem de um perfil sem o alcance, que este run não tem; cobertos por spec de controller |
| Exclusão do registro pelo administrador | O cenário apagaria um registro da base de demonstração, que a suíte usa em outros specs |
| Leitura do registro em PDF (`show`) por id | Fica fora da correção do card: o `show` continua sem `authorize`, e a leitura por id é uma pendência aberta do card |
