# Roteiro E2E: erro de validação ao salvar papel

## Contexto

A tela de permissões (`/permissoes`) é onde a escola cadastra papéis.
O formulário de papel novo (`/permissoes/novo`) abre com uma única aba, "Dados gerais", porque a aba
"Usuários" mostra os vínculos do papel com paginação e filtro, e os dois dependem do papel já
gravado: o filtro do JS navega para a edição do papel e a coleção paginada é montada só em `edit` e
`update`.

Quando o salvamento de um papel novo reprova na validação e o nível de acesso escolhido é
Administrador, Servidor ou Professor, o servidor reusa a tela de `new` para devolver o formulário com
a mensagem.
O defeito é que essa tela renderizava a aba "Usuários" para um papel que ainda não existe, e o
formulário caía em erro no servidor em vez de mostrar a mensagem.

As regras que reprovam o papel novo e as que reprovam o envio com vínculo de usuário completam o
mesmo fluxo:

- permissão de uma funcionalidade que não pertence ao nível de acesso escolhido: a mensagem da regra
  vai para `errors[:base]`, e o formulário precisa exibi-la, no lugar do aviso genérico;
- envio com o vínculo de usuário de outro papel: o vínculo tem de ser descartado, e não derrubar a
  tela para o erro genérico.

A edição de papel gravado segue outro caminho: quando o envio reprova na validação de um vínculo de
usuário, o controller redireciona de volta para a edição com as mensagens no aviso do layout.
O nome do campo do vínculo é o que a mensagem exibe, e ele precisa sair em português ("Unidade não
pode ficar em branco", "Usuário não pode ficar em branco"), e não no nome técnico do atributo.

Oráculo: o status da resposta do envio do formulário, o estado do formulário renderizado (campo com
o erro, mensagem da regra e valor preservado), a lista de abas do formulário (`ul.nav-tabs` dentro de
`form.smart-form`) e, na edição, a tabela de vínculos dentro do painel da aba e o papel ainda na
listagem depois de salvar. Quando o erro volta pelo redirecionamento, o oráculo é o texto do aviso
`#flash-messages .alert-danger` e a contagem de vínculos, que é o que vem do banco.
A tela com o defeito responde 500 (ou leva para o Início com "Ops! Ocorreu um erro") e não tem
formulário nenhum: qualquer asserção sobre o formulário devolvido separa os dois estados.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Usuário com permissão de alteração em papéis: sem ela a listagem não mostra o botão "Nova
  permissão" nem o link "Editar"
- Ao menos um papel gravado com nível de acesso Administrador, Servidor ou Professor: a base de
  demonstração tem vários, e o cenário de edição escolhe o primeiro da listagem

## Cenários

### Caso feliz

#### CT-01: papel novo com nível Administrador e nome em branco volta ao formulário

- **Dado que** o formulário de papel novo está aberto e o nível de acesso escolhido é Administrador
- **Quando** o usuário salva com o nome em branco
- **Então** o servidor responde 200 e o formulário volta com a mensagem de validação, o campo Nome
  marcado em erro e o nível de acesso preservado

Oráculo: o status da resposta do `POST /permissoes` é 200 (com o defeito é 500, e a página é a de
exceção do Rails), o formulário `form.smart-form` está na página, o campo `#role_name` está vazio e
o grupo do campo tem a classe `error` com a mensagem "não pode ficar em branco", e o nível de acesso
continua "administrator".

**Detalhes Técnicos:**
- URL: `/permissoes/novo`
- Seletor do nome: `#role_name`
- Seletor do nível de acesso: `#s2id_role_access_level a.select2-choice`, com as opções em
  `#select2-drop ul.select2-results li`; o valor vai no campo oculto `#role_access_level`
- Envio: `form.smart-form button[type=submit]`; a espera é pela resposta de um `POST` em
  `/permissoes`
- Asserções: `resposta.status() === 200`, `.control-group.error .help-inline` com "não pode ficar em
  branco", `#role_access_level` com valor `administrator`

#### CT-02: o formulário devolvido pelo erro não traz a aba "Usuários"

- **Dado que** o formulário de papel novo está aberto e o nível de acesso escolhido é Administrador
- **Quando** o usuário salva com o nome em branco
- **Então** o formulário devolvido mostra só a aba "Dados gerais", sem a aba nem o painel de
  usuários

Oráculo: ausência de `#li-users` e de `#users` dentro do formulário depois do envio, e a lista de
abas igual a `['Dados gerais']`. É a mesma tela que o formulário de papel novo mostra antes de
salvar: um papel sem id não tem vínculo para listar.

**Detalhes Técnicos:**
- Mesmos passos e mesmos seletores do CT-01
- Asserções: `form.smart-form #li-users` com contagem 0, `form.smart-form #users` com contagem 0,
  `ul.nav-tabs li` do formulário com o texto `['Dados gerais']`

### Validações

#### CT-03: nome repetido com nível Servidor volta ao formulário com o erro de nome em uso

- **Dado que** o formulário de papel novo está aberto com o nome "Pais", que já existe, e o nível
  de acesso Servidor
- **Quando** o usuário salva
- **Então** o servidor responde 200, o formulário volta com a mensagem "já está em uso", o nome e o
  nível digitados são preservados e a aba "Usuários" não aparece

Oráculo: status 200 da resposta do `POST /permissoes`, `#role_name` com o valor digitado, o grupo do
campo em erro com "já está em uso" e `#li-users` ausente. Nada é gravado: a validação reprova, e o
nome é o de um papel que já existe na base de demonstração.

**Detalhes Técnicos:**
- URL: `/permissoes/novo`
- Seletor do nome: `#role_name`, com o valor `Pais`
- Seletor do nível de acesso: o mesmo do CT-01, com a opção "Servidor" (`employee`)
- Asserções: `resposta.status() === 200`, `#role_name` com valor `Pais`, `.control-group.error
  .help-inline` com "já está em uso", `#role_access_level` com valor `employee`, `#li-users` com
  contagem 0

### Bordas

#### CT-04: papel novo abre sem a aba "Usuários"

- **Dado que** o usuário abre o formulário de papel novo
- **Quando** a tela termina de carregar
- **Então** o formulário mostra só a aba "Dados gerais"

Oráculo: `ul.nav-tabs li` do formulário com o texto `['Dados gerais']`, e `#li-users` e `#users`
ausentes. É o estado de referência que o formulário devolvido pelo erro precisa repetir.

**Detalhes Técnicos:**
- URL: `/permissoes/novo`
- Asserções: `form.smart-form #li-users` com contagem 0, `form.smart-form #users` com contagem 0

#### CT-05: papel gravado continua mostrando a aba "Usuários" com a lista de vínculos

- **Dado que** a listagem de permissões tem um papel de nível Administrador, Servidor ou Professor
- **Quando** o usuário abre a edição desse papel
- **Então** o formulário mostra as abas "Dados gerais" e "Usuários", e o painel de usuários traz a
  tabela de vínculos com o contador de registros

Oráculo: presença de `#li-users` e, dentro de `#users`, da tabela `#resources` com o corpo
`#user-roles` e do contador `#page_entries_info`. Um papel sem id não tem aba; um papel gravado tem,
e é isso que a correção não pode tirar.

**Detalhes Técnicos:**
- URL: `/permissoes`, com o link "Editar" da primeira linha cujo "Nível de acesso" seja
  Administrador, Servidor ou Professor
- Seletores: `#resources tbody tr` para as linhas, o terceiro `td` para o nível de acesso e o link
  "Editar" da linha
- Asserções: `#li-users` visível, `#users #user-roles` presente, `#users #page_entries_info` com o
  texto do contador

### Validações da regra de permissão

#### CT-06: permissão incompatível com o nível volta com a mensagem da regra

- **Dado que** o formulário de papel novo está aberto com o nome preenchido e o nível de acesso
  Professor, e a funcionalidade "API de integração" está liberada para alteração
- **Quando** o usuário salva
- **Então** o servidor responde 200, o formulário volta com a mensagem "Funcionalidade API de
  integração não pertence ao nível de acesso Professor.", o nome e o nível são preservados, a aba
  "Usuários" não aparece e nada é gravado

Oráculo: status 200 da resposta do `POST /permissoes`, o bloco de erro de base do formulário com a
mensagem da regra, a ausência do aviso genérico "Por favor, verifique os campos obrigatórios e tente
novamente.", `#role_name` e `#role_access_level` com os valores do envio e o papel ausente da
listagem. A tela com o defeito mostra só o aviso genérico, e é o texto da regra que separa os dois
estados.

**Detalhes Técnicos:**
- URL: `/permissoes/novo`
- O formulário esconde a funcionalidade que não pertence ao nível escolhido e a deixa como "Sem
  acesso": a liberação é feita no campo oculto `role[permissions_attributes][N][permission]` da
  funcionalidade `ieducar_api_configurations`, o mesmo caminho de quem a libera pelo console do
  navegador
- A funcionalidade precisa ser liberada DEPOIS da escolha do nível: o `change` do nível reescreve as
  permissões incompatíveis para "Sem acesso"
- Asserções: `resposta.status() === 200`, `.col-sm-12 > .alert-danger` com a mensagem da regra, o
  aviso genérico ausente, `#role_name` e `#role_access_level` preservados, `#li-users` com contagem 0
  e nenhuma linha da listagem com o nome do papel do envio

### Bordas do envio

#### CT-07: vínculo de usuário de outro papel no envio volta ao formulário

- **Dado que** o formulário de papel novo está aberto com o nome em branco e o nível Administrador, e
  o envio leva o vínculo de usuário de um papel já gravado
- **Quando** o usuário salva
- **Então** o servidor responde 200, o formulário volta com o erro do Nome em branco e o nível
  preservado, e a tela não vai para o Início com "Ops! Ocorreu um erro"

Oráculo: status 200 da resposta do `POST /permissoes`, `form.smart-form` na página, o erro "não pode
ficar em branco" no campo Nome e o texto "Ops! Ocorreu um erro" ausente. Com o defeito a resposta é
500 (ou o redirecionamento para o Início), e o formulário não está na página.

**Detalhes Técnicos:**
- URL: `/permissoes/novo`, com os campos `role[user_roles_attributes][0][id]`, `[user_id]` e
  `[unity_id]` acrescentados ao formulário, com os valores lidos do primeiro vínculo do papel de
  nível Administrador que a listagem mostra
- A tela de papel novo não tem campo de vínculo: os campos são acrescentados pelo `page.evaluate`, o
  mesmo caminho de quem os adiciona ao formulário pelo console do navegador
- Asserções: `resposta.status() === 200`, caminho da página `/permissoes`,
  `.control-group.error .help-inline` com "não pode ficar em branco", `#role_access_level` com valor
  `administrator` e nenhum texto "Ops! Ocorreu um erro"

### Não regressão da edição

#### CT-08: papel gravado continua salvando pela edição

- **Dado que** o usuário abre a edição de um papel gravado com nível Administrador, Servidor ou
  Professor
- **Quando** o usuário salva o formulário sem alterar nada
- **Então** o servidor responde 302, a listagem volta e o papel continua nela

Oráculo: status 302 da resposta do envio da edição, o caminho da listagem e o papel ainda na tabela.
O formulário de edição manda os vínculos de usuário indexados por posição; com o defeito o envio cai
em 500 (`UnknownAttributeError`) e a tela não volta para a listagem.

**Detalhes Técnicos:**
- URL: `/permissoes/<id>/editar`, aberta pelo link "Editar" da primeira linha cujo "Nível de
  acesso" seja Administrador, Servidor ou Professor
- Envio: `form.smart-form button[type=submit]`; a espera é pela resposta do envio
- Asserções: `resposta.status() === 302`, caminho da página `/permissoes` e o link "Editar" do
  papel enviado na tabela

### Mensagens do vínculo na edição

#### CT-09: vínculo sem unidade volta com o nome do campo em português

- **Dado que** o usuário abre a edição de um papel gravado com nível Professor ou Servidor, abre a
  aba "Usuários" e acrescenta um vínculo escolhendo um usuário
- **Quando** o usuário salva com a unidade do vínculo em branco
- **Então** o servidor responde 302, a edição volta com o aviso "Unidade não pode ficar em branco" e
  o vínculo não é gravado

Oráculo: o texto do aviso de alerta do layout depois do redirecionamento e o total de vínculos do
rodapé da tabela, que é a contagem que vem do banco. Sem a tradução, o nome do campo sai como
"User roles unity", e é o texto do aviso que separa os dois estados. O total igual antes e depois é
a prova de que a validação não gravou nada.

**Detalhes Técnicos:**
- URL: `/permissoes/<id>/editar`, aberta pelo link "Editar" da primeira linha cujo "Nível de
  acesso" seja Professor ou Servidor; a aba "Usuários" abre pelo link `#a-users`
- A linha nova entra pelo link `a.add_fields` ("Adicionar permissão"), que numera os campos dela
- O usuário é escolhido no select2 remoto: o clique vai em `#user-roles tr:last-child td:first-child
  a.select2-choice`, a busca só dispara com três caracteres em `#select2-drop .select2-input`, e a
  opção é uma `li.select2-result-selectable` da lista que chega por ajax
- Envio: `form.smart-form button[type=submit]`; a espera é pela resposta do envio
- Asserções: `resposta.status() === 302`, o aviso `#flash-messages .alert-danger` com o texto
  `['Unidade não pode ficar em branco']` e `#users #page_entries_info` com o mesmo total de antes

#### CT-10: vínculo com usuário e unidade em branco volta com uma mensagem por campo

- **Dado que** o usuário abre a edição de um papel gravado com nível Professor ou Servidor que já tem
  vínculo de usuário, e o envio leva o vínculo com usuário e unidade em branco
- **Quando** o usuário salva
- **Então** o servidor responde 302, a edição volta com o aviso "Usuário não pode ficar em branco e
  Unidade não pode ficar em branco" e o vínculo continua gravado como estava

Oráculo: o texto do aviso, com uma mensagem por campo e sem repetição, e os campos do vínculo
relidos do banco depois do redirecionamento. Sem a tradução saem "User roles user" e "User roles
unity"; se o envio tivesse gravado, o vínculo voltaria com os campos em branco.

**Detalhes Técnicos:**
- URL: a mesma do CT-09, com a aba "Usuários" aberta
- A linha em branco que o link "Adicionar permissão" acrescenta é descartada pelo `reject_if:
  :all_blank` antes da validação: as duas mensagens só aparecem num vínculo já gravado, cujos campos
  são apagados no envio (`role[user_roles_attributes][N][user_id]` e `[unity_id]` em branco), o mesmo
  pedido de quem limpa os dois campos da linha no navegador
- Asserções: `resposta.status() === 302`, o aviso `#flash-messages .alert-danger` com o texto
  `['Usuário não pode ficar em branco e Unidade não pode ficar em branco']`, e a linha do vínculo
  (achada pelo `input[name$="[id]"]`) com o usuário e a unidade que tinha antes do envio

## Autovalidação do roteiro

| Critério de aceite | Cenário | Verificação |
|---|---|---|
| Papel novo com nível Administrador, Servidor ou Professor volta ao formulário com a mensagem quando a validação reprova | CT-01, CT-03, CT-06 | Coberto; status 200 do envio e mensagem do campo (ou da regra) no formulário devolvido |
| O formulário devolvido é o mesmo que o papel novo mostra hoje, sem a aba "Usuários" | CT-02, CT-04, CT-06 | Coberto; ausência de `#li-users` e `#users` nos três estados |
| A edição de papel gravado não muda: a aba "Usuários" continua lá | CT-05, CT-08 | Coberto; aba e tabela de vínculos presentes na edição, e o envio da edição volta para a listagem com o papel na tabela |
| Nome repetido também é um erro de validação que devolve o formulário | CT-03 | Coberto; mensagem "já está em uso" |
| Permissão incompatível com o nível mostra a mensagem da regra, e não o aviso genérico | CT-06 | Coberto; texto da regra no bloco de erro de base, aviso genérico ausente |
| Vínculo de usuário de outro papel no envio da criação não derruba a tela | CT-07 | Coberto; resposta 200 com o erro do Nome no formulário |
| Vínculo sem unidade volta com o nome do campo em português | CT-09 | Coberto; aviso "Unidade não pode ficar em branco" e total de vínculos inalterado |
| Vínculo com usuário e unidade em branco volta com as duas mensagens, uma por campo, sem repetição | CT-10 | Coberto; aviso "Usuário não pode ficar em branco e Unidade não pode ficar em branco" e o vínculo ainda gravado |

Achados e decisões:

| Achado | Decisão | Evidência |
|---|---|---|
| O critério fala em "erro 500" e a tela de demonstração roda em desenvolvimento, onde o Rails mostra a página de exceção em vez do redirecionamento que a produção faz | O cenário mede o status da resposta, que é 500 nos dois ambientes; a diferença é só a tela que o Rails desenha | `app/controllers/application_controller.rb:528-534`; captura antes com a página `NoMethodError in Roles#create` |
| A aba "Usuários" não aparece para papéis de nível Pais e Aluno, nem depois de gravados | Os cenários usam os três níveis que têm a aba, que são os do defeito | `app/views/roles/_form.html.erb:5` |
| O formulário de papel novo não tem campo de vínculo de usuário, então nada é gravado nos cenários de erro | CT-03 roda uma validação que reprova antes de qualquer escrita; CT-07 acrescenta os campos de vínculo pelo navegador e também reprova na validação do nome | `app/models/role.rb:21` |
| O formulário de edição manda os vínculos indexados por posição ("0", "1"...), e não uma lista | O filtro de vínculos do controller converte as duas formas antes de escolher o que é atribuível ao papel; CT-07 cobre a forma da criação e CT-08 a da edição | `app/controllers/roles_controller.rb:117-129`; parâmetros do envio no log de desenvolvimento |
| O aviso de sucesso do papel não aparece na listagem depois do salvamento | A base de demonstração tem sincronizações do i-Educar não notificadas, e o aviso delas é escrito no mesmo `flash[:notice]` da requisição seguinte, no lugar da mensagem do papel. O cenário confere a listagem em vez do aviso | `app/controllers/application_controller.rb:181-196`; página do envio com o aviso "Integração com i-Educar realizada com sucesso!" no lugar do aviso do papel |
| O aviso genérico do simple_form e o bloco de erro de base usam a mesma classe `alert-danger` | O cenário distingue pelo pai do bloco (`.col-sm-12` para o erro de base, filho direto do formulário para o aviso genérico) | `app/views/shared/_base_error_alert.erb:2-3` |
| O envio recusado da edição não devolve o formulário: redireciona para a edição e leva a mensagem no aviso do layout | CT-09 e CT-10 medem o texto do aviso `#flash-messages .alert-danger`; o formulário com o campo em erro não existe nesse caminho | `app/controllers/roles_controller.rb:65-68` |
| A unidade do vínculo só é exigida nos níveis que trabalham numa escola | Os dois cenários escolhem papel de nível Professor ou Servidor; num papel de nível Administrador a unidade em branco não reprova e a mensagem não aparece | `app/models/user_role.rb:11` |
| O vínculo é um select2 remoto e a busca só responde depois de meio segundo, com o aviso de "nenhum resultado" na lista enquanto isso | A escolha espera a opção selecionável que casa com o termo digitado, e não a primeira linha da lista | Captura da lista aberta com o aviso antes do resultado; `app/assets/javascripts/select2_remote.js:7-13` |
| A linha em branco de "Adicionar permissão" não chega à validação | CT-10 usa um vínculo já gravado, com os campos apagados no envio; CT-09 usa a linha nova com o usuário escolhido e só a unidade em branco | `app/models/role.rb:18` |

Contadores: 10 cenários, 10 cobertos, 10 verificados na tela, 0 não verificados, 0 critérios sem
cenário.

## Divergências contra o pedido

Nenhuma. Com a correção, o envio com validação reprovada devolve o formulário com a mensagem (do
campo ou da regra de permissão), a aba "Usuários" só aparece em papel gravado, o vínculo de outro
papel é descartado sem derrubar a tela e a edição continua salvando.
Na edição, o erro do vínculo de usuário sai em português: "Unidade não pode ficar em branco" quando
só a unidade falta, e uma mensagem por campo quando faltam os dois.
