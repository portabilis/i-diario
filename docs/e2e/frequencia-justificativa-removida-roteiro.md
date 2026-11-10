# Roteiro E2E: salvar frequência quando a justificativa de falta não existe mais

## Contexto

A frequência (diária e em lote) grava a linha do aluno com o `absence_justification_student_id` que
chega de um campo oculto calculado na abertura da tela.

Entre a abertura e o salvamento a justificativa pode ser excluída (outra aba, outra sessão ou a
rotina que recria as justificativas da frequência). O id que chega não existe mais, a chave
estrangeira `daily_frequency_students_absence_justification_student_id_fk` é violada, a transação
inteira volta e o professor perde o lançamento da turma.

O contrato, pela decisão de produto registrada na issue: a frequência passa a ser salva assim mesmo,
a linha do aluno afetado fica sem a justificativa (falta não justificada) e a tela avisa, **pelo
nome**, quais alunos ficaram sem ela.

Telas envolvidas:

- **Frequência em lote** (`/frequencia-em-lote/novo` -> `create_or_update_multiple`): envia a turma
  por JSON e navega com `redirect_url` só quando a resposta traz `success: true`.
- **Diário de frequência** (`/diario-de-frequencia/novo` -> `edit_multiple`): envia o formulário
  por PUT e volta para a própria tela com o flash.

**Como o roteiro reproduz a condição sem apagar dado da base.** O defeito precisa que o id do
vínculo não exista mais. O roteiro troca, no navegador, o valor do campo oculto
`.hidden-justified` por um id inexistente antes de salvar: o servidor recebe exatamente o que
receberia com a justificativa já excluída, e nenhum registro da base é removido. Alunos com
justificativa vigente não entram no cenário: o servidor reaplica a justificativa que ainda existe
(`AbsenceJustificationPreserver`) antes de sanear, então um id antigo nunca venceria uma
justificativa viva.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Perfil com turma e disciplina alocadas no quadro de aulas, com calendário letivo no ano corrente
  e alunos enturmados. A data do cenário é derivada do ano letivo do perfil (`user[current_school_year]`)
  e cai no primeiro dia útil a partir de `04/05`, tentando os seguintes quando o calendário recusa
- Nenhum cenário cria justificativa nem aluno: a frequência é gravada pelo próprio fluxo da tela

## Cenários

### Caso do defeito

#### CT-01: frequência em lote salva a turma e avisa quem ficou sem a justificativa

- **Dado que** a frequência em lote abre para a turma do perfil em um dia letivo, com a tabela de
  alunos montada
- **Quando** o campo de justificativa de um aluno sem justificativa vigente recebe um id
  inexistente e o lançamento é salvo
- **Então** o lançamento é gravado, a tela volta para a seleção de frequência com a mensagem de
  sucesso e o aviso nomeia exatamente o aluno afetado, sem erro

Oráculo: o flash renderizado em `#flash-messages` depois do salvamento. O aviso de
justificativa removida nomeia o aluno afetado e não nomeia os demais alunos da tabela; a mensagem
de sucesso está presente e não há `alert-danger` de erro no flash.
Cada aluno entra na lista numa linha só, com o nome social e o nome de registro quando há nome
social, porque o formato de duas linhas da célula da tabela não separa um aluno do outro numa
lista corrida.
Sem o conserto a chave estrangeira estoura no `save!`, a transação volta e a resposta é erro: nem o
`redirect_url` navega nem as duas mensagens aparecem (o JS mostra a notificação genérica de erro).

**Detalhes Técnicos:**
- URL: `/frequencia-em-lote/novo`, datas preenchidas e `Carregar`; navega para
  `/frequencia-em-lote/create_or_update_multiple?...`
- Seletores: `#frequency_in_batch_form_start_date`, `#frequency_in_batch_form_end_date`,
  `input[value='Carregar']`, `#frequency-batch-form tbody tr`, `.hidden-justified`,
  `#save-frequencies-btn`, `#flash-messages .alert-warning`, `#flash-messages .alert-success`
- Campo de data: máscara `99/99/9999`, `fill()` não fixa o valor; a data entra por clique,
  `ControlOrMeta+a` e digitação (`data-mask` em `#frequency_in_batch_form_start_date`)
- A linha afetada é a primeira linha persistida, sem justificativa e com o campo habilitado
- Espera: `#frequency_in_batch_form_start_date` visível (`timeout: 15000`); URL de volta em
  `/frequencia-em-lote/novo` depois do salvamento (redireciona o `redirect_url` da resposta JSON)

#### CT-02: frequência em lote sem justificativa ausente não avisa

- **Dado que** a mesma turma e o mesmo dia letivo do CT-01
- **Quando** o lançamento é salvo sem tocar em nenhum campo de justificativa
- **Então** o lançamento é gravado com a mensagem de sucesso e **nenhum** aviso de justificativa
  removida aparece

Oráculo: `#flash-messages .alert-success` presente e `#flash-messages .alert-warning` ausente.
É o controle do CT-01: garante que o aviso não aparece em todo salvamento, só quando um id enviado
não corresponde a um vínculo vigente.

**Detalhes Técnicos:**
- Mesma navegação e mesmos seletores do CT-01, sem alterar o `.hidden-justified`

#### CT-03: diário de frequência salva a turma e avisa quem ficou sem a justificativa

- **Dado que** o diário de frequência abre para a turma e a disciplina do perfil em um dia letivo,
  com a aula selecionada e a tabela de alunos montada
- **Quando** o campo de justificativa de um aluno sem justificativa vigente recebe um id
  inexistente e o lançamento é salvo
- **Então** o lançamento é gravado, a tela volta para o próprio diário com a mensagem de sucesso e
  o aviso nomeia exatamente o aluno afetado, sem erro

Oráculo: o flash renderizado em `#flash-messages` depois do salvamento, idêntico ao CT-01 mas pelo
caminho do formulário (PUT), que é o outro controller atendido pela correção. Sem o conserto a
resposta é erro e nenhuma das mensagens aparece.

**Detalhes Técnicos:**
- URL: `/diario-de-frequencia/novo`; a data entra por clique, `ControlOrMeta+a` e digitação; a aula
  é escolhida no select2 (`#s2id_class_numbers` e a opção na lista do dropdown); `Carregar` navega
  para `/diario-de-frequencia/edit_multiple?...`
- Seletores: `#daily_frequency_frequency_date`, `#s2id_class_numbers`,
  `.select2-drop-multi .select2-results li`, `input[value='Carregar']`, `form.daily_frequency`,
  `.hidden-justified`, `form.daily_frequency input[type=submit][value='Salvar']`, `#flash-messages`
- O envio mantém a URL em `/diario-de-frequencia/edit_multiple?...` (o `redirect_to` usa o caminho
  com os parâmetros do lançamento) e renderiza o flash

## Autovalidação do roteiro

Cobertura: os critérios da issue ("salvar a frequência mesmo com a justificativa removida", "a tela
avisa pelo nome quais alunos ficaram sem ela") são exercitados nas duas telas atendidas pela
correção, uma por controller, mais o controle de que o aviso não aparece sem id ausente.

| Achado | Decisão | Evidência |
|---|---|---|
| Critério "a linha do aluno afetado fica sem a justificativa" | Coberto de forma indireta: o aviso só é montado com o aluno cujo id enviado não era vínculo vigente, e a mensagem diz que a falta foi registrada como não justificada | `app/controllers/concerns/missing_absence_justification_handling.rb` |
| Aluno com justificativa vigente | Fora do cenário, de propósito: o `AbsenceJustificationPreserver` reaplica a justificativa viva antes do saneamento, então o id antigo não venceria | `app/services/absence_justification_preserver.rb` |
| Exclusão real da justificativa na base | Descartada: o roteiro não apaga registro. A condição "id inexistente" é reproduzida no campo oculto, que é o mesmo dado que o servidor recebe | `app/views/daily_frequencies_in_batchs/_student_fields.html.erb` |
| Fluxo `-1` ("justificar agora") | Fora do escopo: o `-1` é o marcador de criação, tratado antes do saneamento nas duas telas | `spec/controllers/daily_frequencies_controller_spec.rb` |
| `CT` sem critério | Nenhum: CT-01 e CT-03 rastreiam "salva e avisa" em cada tela; CT-02 é o controle do aviso | - |
| `CT` sem tela ou passo inicial | Nenhum: todos abrem `/frequencia-em-lote/novo` ou `/diario-de-frequencia/novo`, mapeados em `config/routes.rb` | `config/routes.rb:401` e `config/routes.rb:411` |
| Critério com dois entendimentos (salvar e avisar x abortar) | Decidido pelo que o código faz hoje: salva a turma, limpa o id e avisa | `app/controllers/daily_frequencies_in_batchs_controller.rb:201-205` |

## Divergências contra o critério de aceite

Nenhuma: com a justificativa removida o lançamento da turma é gravado nas duas telas e o aviso
nomeia o aluno afetado, sem erro e sem perder a frequência.
