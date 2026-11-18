# Roteiro E2E: registro de notas parciais com o perfil sem turma

## Contexto

O formulário do registro de notas parciais monta a lista de alunos no servidor, a partir da turma do perfil do usuário; o campo Turma do próprio formulário permite escolher outra turma para o relatório.
Com o perfil sem turma, não há turma para consultar matrículas: o formulário abre com o campo Turma em branco, a lista de alunos vazia e a etapa em branco, até a pessoa escolher a turma.
No envio do formulário sem turma, a validação de presença que já existe responde na própria tela.
Escolhida a turma no próprio formulário, a configuração de avaliação vem dela e não da turma do perfil, então o relatório é gerado com o perfil sem turma.

Telas envolvidas:

- **Registro de notas parciais** (`/relatorios/registro-de-notas-parciais`), formulário com Escola, Turma, Aluno, Etapa e o botão Imprimir (view `app/views/partial_score_record_report/form.html.erb`).
- **Alterar perfil**, o seletor de perfil do topo da tela (`/conta/editar`), usado para chegar ao estado sem turma e para devolver o perfil ao que era (componente `app/javascript/components/ProfileChanger.vue`).

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Usuário do `.env.e2e` com papel de administrador: é esse papel que recebe a opção em branco no campo Turma do perfil, e é por ela que o cenário chega ao estado sem turma.

O spec lê o perfil que encontrou no começo e o devolve no fim, inclusive quando a asserção falha.
O perfil é coluna de `users` no banco, não de sessão: enquanto o estado sem turma está no ar, toda requisição do usuário atende sem turma, e por isso o arquivo se declara serial e pede rodada isolada.

A devolução do perfil passa pelo formulário do seletor: turma, professor e disciplina voltam, e a área de conhecimento, que o formulário preenche junto com a disciplina quando ela tem uma só, pode ficar preenchida onde antes estava vazia.

## Cenários

### Controle

#### CT-01: com turma no perfil, o formulário abre com a turma e a lista de alunos

- **Dado que** o perfil do usuário tem turma selecionada
- **Quando** o usuário abre o registro de notas parciais
- **Então** a tela responde 200, o campo Turma abre com a turma do perfil e a lista de alunos vem montada com os alunos dela

**Detalhes Técnicos:**

- Caminho: `/relatorios/registro-de-notas-parciais`
- Oráculo: status 200 e título `Registro de notas parciais`; `#partial_score_record_report_form_classroom_id` com valor numérico; o atributo `data-elements` de `#partial_score_record_report_form_students_ids` com mais de um elemento (o primeiro é a opção em branco do select2, os demais são os alunos)
- É o controle da correção: uma guarda larga demais, que devolvesse lista vazia para todo mundo, passaria no cenário do defeito e seria uma regressão que ninguém veria

### Caso do defeito

#### CT-02: sem turma no perfil, o formulário abre em branco em vez de estourar

- **Dado que** o perfil do usuário está sem turma
- **Quando** o usuário abre o registro de notas parciais
- **Então** a tela responde 200 e o formulário abre com a Turma em branco, a lista de alunos vazia e sem a página de exceção

**Detalhes Técnicos:**

- Caminho: `/relatorios/registro-de-notas-parciais`, com o perfil sem turma
- Como chegar ao estado: em `/conta/editar`, abrir `Alterar perfil`, escolher a opção em branco do campo Turma e enviar o formulário; o envio sem turma grava o perfil sem turma, sem disciplina e sem professor
- Oráculo: status 200 e título `Registro de notas parciais`; `form.smart-form` visível; `#partial_score_record_report_form_classroom_id` vazio; `data-elements` de `#partial_score_record_report_form_students_ids` igual a `[]`
- Sem o conserto a navegação devolve a página de exceção do Rails (`ActiveRecord::RecordNotFound: Couldn't find Classroom without an ID`) e o título da página deixa de ser o do relatório

#### CT-03: o envio sem turma devolve o formulário com a mensagem do campo

- **Dado que** o perfil do usuário está sem turma e o formulário abriu com o campo Turma em branco
- **Quando** o usuário clica em `Imprimir`
- **Então** a aba do envio mostra o formulário de novo, com a mensagem `não pode ficar em branco` no campo Turma, em vez da página de exceção

**Detalhes Técnicos:**

- Caminho: `POST /relatorios/registro-de-notas-parciais`, com o formulário aberto em `/relatorios/registro-de-notas-parciais`
- O formulário abre o envio em outra aba (`target="_blank"`), então o cenário escuta a nova página do contexto antes do clique
- Oráculo: título da aba do envio igual a `Registro de notas parciais`; `.control-group.partial_score_record_report_form_classroom_id .help-inline` com o texto `não pode ficar em branco`; `#partial_score_record_report_form_classroom_id` vazio
- Sem o conserto a aba do envio também cai na página de exceção, no mesmo ponto da montagem da lista de alunos

#### CT-04: com a turma escolhida no formulário, o Imprimir gera o relatório

- **Dado que** o perfil do usuário está sem turma e o formulário abriu em branco
- **Quando** o usuário escolhe a Turma e a Etapa no próprio formulário e clica em `Imprimir`
- **Então** o envio redireciona para o PDF do relatório da turma escolhida, e o arquivo servido é um PDF de verdade

**Detalhes Técnicos:**

- Caminho: `POST /relatorios/registro-de-notas-parciais`, com a Turma `6º Ano 1 - M` e a Etapa `3º Trimestre` escolhidas em `/relatorios/registro-de-notas-parciais`
- A Turma e a Etapa são select2 do lado do servidor: o campo só abre com a lista carregada, e as etapas chegam por AJAX depois da turma, então a abertura é tentada de novo até a opção aparecer
- O formulário abre o envio em outra aba (`target="_blank"`)
- Oráculo: status `302` do envio; `Location` terminando em `.pdf`; o arquivo buscado pelo browser responde `200` com `Content-Type` de PDF, assinatura `%PDF-` e mais de 1 KB
- Sem o conserto a configuração de avaliação é buscada pela turma do perfil, que está vazia, e o envio responde `500` (página de exceção do Rails; em produção, o redirecionamento para o Início com `Ops! Ocorreu um erro`), sem gerar arquivo

## Autovalidação do roteiro

Cobertura: o critério da issue ("a tela abre com o formulário, com a lista de alunos vazia, até a pessoa escolher a turma") é exercitado por CT-02, e CT-04 fecha o mesmo critério no passo seguinte, com a turma escolhida e o relatório emitido; CT-01 é o controle de que a lista continua sendo montada para quem tem turma, e CT-03 cobre o envio do formulário sem turma.
Navegabilidade: os quatro cenários foram percorridos na tela do run antes de virarem spec.

| Achado | Decisão | Evidência |
|---|---|---|
| O critério pede o formulário aberto com a lista vazia, e a issue cita também a "mensagem pedindo a escolha da turma" como alternativa | A tela escolhida é a do formulário, que já tem o campo Turma e a validação: nenhuma mensagem nova foi criada, e CT-03 prova que o envio sem turma recebe a validação na própria tela | `app/forms/partial_score_record_report_form.rb:12` já valida a presença de `classroom_id` |
| O estado sem turma depende do papel do usuário | A opção em branco no campo Turma do perfil só existe para papel que não é de professor; o usuário do `.env.e2e` é administrador, e o estado é alcançável pela tela | `app/javascript/components/CurrentClassroom.vue:72-73` monta a lista de turmas com uma opção vazia quando o papel não é de professor |
| A lista de alunos vazia poderia vir de consulta sem resultado em vez da guarda | O cenário confere também a Turma em branco e a ausência da página de exceção: com turma, a lista vem preenchida no CT-01 | Sem o conserto o CT-02 falha com a página de exceção, e não com lista vazia |
| O relatório já tem spec de E2E para a emissão do PDF | Os dois convivem: o spec da emissão parte de um perfil com turma; este cobre o perfil sem turma, do formulário em branco até o PDF | `spec/e2e/registro-de-notas-parciais.spec.js` |
| A lista de Aluno não se atualiza ao trocar a Turma no formulário | Defeito anterior a este card, com card próprio: o envio sem aluno escolhido emite a turma inteira, e é assim que o CT-04 confere a emissão | `app/assets/javascripts/views/partial_score_record_report/form.js:7` escreve a resposta da busca em `students_id`, campo que a view renomeou para `students_ids` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Escolher um aluno da turma escolhida no formulário | A lista de Aluno não se atualiza ao trocar a Turma (defeito anterior a este card, com card próprio), e o envio com o Aluno em branco emite a turma inteira, que é o que o CT-04 confere |
| Chamada JSON de `students_by_daily_note` sem `classroom_id` | Devolve 500 por outro motivo (a action não monta o formulário), fora do escopo deste card e registrado como pendência da fase de implementação |
| Professor sem turma no perfil | O seletor de perfil exige turma para o papel de professor; o caminho do perfil sem turma é o de quem não é professor |

## Divergências contra o critério de aceite

Nenhuma: com o perfil sem turma o formulário abre com a turma e a lista de alunos em branco, o envio sem turma recebe a mensagem do campo, e escolhidas a Turma e a Etapa no formulário o relatório é gerado; com turma no perfil a lista continua sendo montada.
