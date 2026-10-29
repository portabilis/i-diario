# Roteiro E2E: registro de avaliações numéricas e a etapa da turma escolhida

## Contexto

O "Registro de avaliações numéricas" (`/relatorios/registro-de-avaliacoes`, view `app/views/exam_record_report/form.html.erb`) emite um PDF por turma, disciplina e etapa.
A etapa vem de um de dois calendários: o da escola (`school_calendar_step_id`) ou o próprio da turma (`school_calendar_classroom_step_id`).
Turma com calendário próprio usa as etapas da turma; as demais usam as etapas da escola (`ExamRecordReportForm#classroom_steps?`, `app/forms/exam_record_report_form.rb`).

A tela desenha os dois campos, cada um num contêiner (`[school-step-container]` e `[classroom-step-container]`), e esconde o que não vale para a turma.
Ao trocar a turma, o script limpa os dois campos de etapa e dispara duas buscas independentes: a de etapas, pela resposta de `fetch_step` (`step_type` e `steps`), e a de disciplinas.
A falha da busca de etapas não impede a das disciplinas: a etapa fica em branco e a mensagem de erro aparece.

O formulário recusa, com a mensagem "não pertence ao calendário da turma selecionada" no campo Etapa, a etapa que não pertence ao calendário da turma escolhida: etapa do outro tipo, etapa de outra turma e id inexistente.
A recusa acontece na validação, antes de o relatório ser montado: o cabeçalho do relatório e a busca da etapa só recebem etapa do calendário da turma.

Oráculo: o formulário renderizado na aba que o Imprimir abre (mensagem no campo Etapa; uma página de erro nessa aba não tem o campo nem a mensagem), no CT-07, a resposta do `POST` (PDF, ou o formulário com o aviso de resultado vazio), no CT-08, o texto do PDF baixado, e, nos CT-09 e CT-10, a resposta de disciplinas do servidor comparada com o que o campo Disciplina mostra, mais a mensagem em `#flash-messages`.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run e sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- O usuário do `.env.e2e` precisa ter no perfil um professor vinculado a mais de uma turma na escola do perfil (CT-01 a CT-03, CT-09 e CT-10) e uma turma no perfil que siga as etapas da escola, com disciplina (CT-04 a CT-07), com nota lançada em alguma etapa (CT-08).
  Na base demo, as turmas do professor do perfil seguem as etapas da escola, e o 3º trimestre tem notas lançadas na turma e disciplina do perfil.
- Os cenários de etapa fora do calendário enviam a requisição com os campos de etapa preenchidos pelo próprio navegador (o valor vai no `input` hidden do select2, ou num hidden com o mesmo `name` quando o campo não está na página).
  A tela só oferece etapas da turma escolhida, então o envio de uma etapa de outro calendário não é alcançável pelo clique: é o que o navegador mandava quando a etapa escolhida ficava de uma turma com o outro calendário.

## Cenários

### Troca de turma

#### CT-01: a troca de turma mantém as disciplinas restritas ao professor do perfil
- **Dado que** o formulário abre com a turma do perfil
- **Quando** a turma muda para outra e volta para a do perfil
- **Então** a lista de disciplinas é a mesma da abertura

#### CT-02: a troca de turma só pré-seleciona a disciplina quando há uma única opção
- **Dado que** o formulário abre com a turma do perfil
- **Quando** a turma muda para outra
- **Então** a disciplina fica escolhida só se a lista tiver uma opção

#### CT-03: a troca de turma deixa a etapa em branco
- **Dado que** o formulário abre com a turma do perfil
- **Quando** a turma muda para outra
- **Então** o campo de etapa visível (o da escola ou o da turma) fica em branco e com opções

**Detalhes Técnicos:**
- Espera: as respostas de `disciplines` e de `fetch_step`, porque as duas buscas saem em paralelo e cada campo é preenchido pela sua
- Asserção: o `.select2-chosen` do campo visível fica vazio e a lista do select2 não fica vazia

### Falha da busca de etapa na troca de turma

Nos dois cenários abaixo a resposta de `fetch_step` é entregue pelo próprio navegador (`page.route`), sem dado novo no banco: o que se exercita é a reação da tela à resposta, não o servidor.

#### CT-09: resposta de etapa que não é JSON mostra a mensagem e carrega as disciplinas
- **Dado que** o formulário abre com uma etapa escolhida e a turma do perfil
- **Quando** a turma muda para outra e `fetch_step` responde com a página HTML da inicial, como no redirect da página de erro
- **Então** os dois campos de etapa ficam em branco, a mensagem "Ocorreu um erro ao buscar a etapa da turma." aparece e o campo Disciplina lista as disciplinas que o servidor devolveu para a turma nova

**Detalhes Técnicos:**
- Rota interceptada: `**/relatorios/fetch_step*`, respondida com `status 200`, `content-type: text/html` e um HTML com `#left-panel`
- Espera: `page.waitForResponse` da URL com `disciplin`, com teto de 20 s; sem ele o cenário não distingue "não saiu a busca" de "saiu devagar"
- Asserção: a lista do campo Disciplina é igual aos `text` da resposta; `#s2id_..._school_calendar_step_id .select2-chosen` e `#s2id_..._school_calendar_classroom_step_id .select2-chosen` vazios; `#flash-messages` contém a mensagem de erro da etapa
- Com a troca travada não sai requisição de disciplinas, a etapa antiga continua na tela e nenhuma mensagem aparece: é o que o cenário reprova

#### CT-10: resposta de etapa no formato de lista é tratada como falha da busca
- **Dado que** o formulário abre com uma etapa escolhida e a turma do perfil
- **Quando** a turma muda para outra e `fetch_step` responde com a lista solta `[{ id, description }]`, o formato anterior ao objeto `{ step_type, steps }`
- **Então** o resultado é o do CT-09: etapa em branco, mensagem de erro e disciplinas carregadas

**Detalhes Técnicos:**
- Rota interceptada: `**/relatorios/fetch_step*`, respondida com `status 200`, `application/json` e o array de etapas
- Asserção: igual ao CT-09

### Etapa conforme o calendário da turma escolhida

#### CT-04: turma que segue a escola mostra só o campo de etapa da escola
- **Dado que** a turma do perfil segue as etapas da escola
- **Quando** o formulário abre
- **Então** o contêiner da etapa da escola está visível, o da etapa da turma está escondido, e o campo Etapa tem opções

**Detalhes Técnicos:**
- Seletores: `[school-step-container]`, `[classroom-step-container]`, `#s2id_exam_record_report_form_school_calendar_step_id`
- Asserção: `toBeVisible` / `toBeHidden` e a lista do select2 não vazia

#### CT-05: etapa da turma enviada para turma que segue a escola volta com erro em Etapa
- **Dado que** a turma do perfil segue as etapas da escola, com disciplina escolhida
- **Quando** o formulário é enviado com o campo de etapa da escola em branco e um id no campo de etapa da turma
- **Então** a aba aberta pelo Imprimir mostra o formulário com "não pertence ao calendário da turma selecionada" no campo Etapa, que continua visível

**Detalhes Técnicos:**
- Envio: `exam_record_report_form[school_calendar_step_id]` = `''`, `exam_record_report_form[school_calendar_classroom_step_id]` = `2147483647` (maior `integer` do PostgreSQL, que não existe como etapa), clique em `#send-form`
- Espera: `page.waitForEvent('popup')` (o formulário tem `target: '_blank'`) e `waitForLoadState`
- Asserção: o `div.controls` do `#s2id_exam_record_report_form_school_calendar_step_id` contém a mensagem
- Navegação manual com o id real de uma etapa de outra turma com calendário próprio (base demo) devolveu a mesma mensagem no campo Etapa

#### CT-06: etapa da escola inexistente volta com erro em Etapa
- **Dado que** a turma do perfil segue as etapas da escola, com disciplina escolhida
- **Quando** o formulário é enviado com um id inexistente no campo de etapa da escola
- **Então** a aba aberta pelo Imprimir mostra o formulário com "não pertence ao calendário da turma selecionada" no campo Etapa

**Detalhes Técnicos:**
- Envio: `exam_record_report_form[school_calendar_step_id]` = `2147483647`, campo da turma em branco
- Asserção: igual ao CT-05

#### CT-07: etapa da escola da própria turma não é recusada
- **Dado que** a turma do perfil segue as etapas da escola, com disciplina escolhida
- **Quando** a primeira etapa da lista é escolhida pelo select2 e o formulário é enviado
- **Então** a resposta é o PDF, ou, sem notas no período, o formulário com "Nenhum resultado foi encontrado para os dados informados"; nunca a recusa da etapa

**Detalhes Técnicos:**
- Espera: `context.waitForEvent('response')` do `POST` em `/relatorios/registro-de-avaliacoes`
- Asserção: status 200; corpo sem a mensagem de recusa; corpo HTML com o aviso de resultado vazio quando não é PDF
- Guarda que a validação de etapa não recusa a etapa válida

### Emissão do PDF

#### CT-08: o registro de avaliações entrega o PDF da turma do formulário
- **Dado que** o formulário abre com a turma e a disciplina do perfil
- **Quando** cada etapa da lista é enviada até uma delas devolver o PDF
- **Então** o PDF traz a turma, a disciplina e a etapa enviadas, e as notas com as casas decimais da configuração de avaliação

**Detalhes Técnicos:**
- Espera: o `download` do PDF ou o formulário de validação na aba aberta pelo Imprimir
- Asserção: o arquivo começa com `%PDF-`; o texto descomprimido contém turma, disciplina, etapa e uma nota no formato `\d,\d{2}`
- A etapa sem nota devolve o formulário com o aviso de validação e o cenário tenta a próxima; nenhuma etapa com nota falha o cenário

## Autovalidação do roteiro

Contadores: 10 critérios de pronto, 10 `CT`, 0 `CT` sem critério, 3 critérios sem `CT` (lacunas declaradas abaixo).

| Critério de pronto | `CT` |
| --- | --- |
| Turma que segue a escola, com etapa de turma enviada: erro em Etapa | CT-05 |
| Turma com calendário próprio, com etapa da escola enviada: erro em Etapa | lacuna |
| Turma com calendário próprio, com id inexistente: erro em Etapa | CT-06 (no sentido da turma que segue a escola) |
| Etapa do tipo certo e da turma escolhida, com notas: PDF sai | CT-07 |
| Sem notas no período: "Nenhum resultado..." | CT-07 |
| Troca de turma entre os dois tipos atualiza o campo Etapa | CT-03, CT-04 (parcial) |
| O PDF traz a turma, a disciplina e a etapa do formulário, com as notas na precisão da configuração | CT-08 |
| Falha da busca de etapa mostra a mensagem e as disciplinas carregam assim mesmo | CT-09, CT-10 |
| Spec de controller cobre os três primeiros casos | fora do E2E (`spec/controllers/exam_record_report_controller_spec.rb`) |
| Fault sem novas ocorrências depois do deploy | fora do E2E |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| Nenhuma turma do professor do perfil na base demo tem calendário próprio | Os cenários com turma de calendário próprio ficam como lacuna; a troca de campo é coberta pelo Jest `spec/javascript/exam_record_report_form.test.js` e o sentido inverso pelo spec de controller | `StepsFetcher#step_type` devolve `general` para as turmas do professor do perfil |
| O envio de etapa de outro calendário não é alcançável pelo clique na tela corrigida | O CT-05 e o CT-06 enviam a requisição pelo navegador, com os campos preenchidos | `app/assets/javascripts/views/exam_record_report/form.js` só oferece etapas da turma escolhida |
| Id real de etapa varia por base | Os specs usam um id que não existe em nenhuma base; o id real foi conferido só na navegação | CT-05, Detalhes Técnicos |
| A troca de turma passou a buscar etapa e disciplinas em paralelo, e a espera só pela resposta de disciplinas deixava o campo Etapa vazio na hora da asserção | O CT-03 passou a esperar as duas respostas | `app/assets/javascripts/views/exam_record_report/form.js:53-64` |
| O sintoma de produção depende de uma resposta de etapa que o servidor da base demo não devolve | Os CT-09 e CT-10 entregam essa resposta pelo navegador, sem dado novo no banco | `spec/e2e/exam_record_report.spec.js`, CT-09 e CT-10 |
