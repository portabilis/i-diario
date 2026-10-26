# Roteiro E2E: erro de validação ao criar papel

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

Oráculo: o status da resposta do envio do formulário, o estado do formulário renderizado (campo com
o erro e valor preservado), a lista de abas do formulário (`ul.nav-tabs` dentro de
`form.smart-form`) e, na edição, a tabela de vínculos dentro do painel da aba.
A tela com o defeito responde 500 e não tem formulário nenhum: qualquer asserção sobre o formulário
reprovada separa os dois estados.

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

## Autovalidação do roteiro

| Critério de aceite | Cenário | Verificação |
|---|---|---|
| Papel novo com nível Administrador, Servidor ou Professor volta ao formulário com a mensagem quando a validação reprova | CT-01, CT-03 | Coberto; status 200 do envio e mensagem do campo no formulário devolvido |
| O formulário devolvido é o mesmo que o papel novo mostra hoje, sem a aba "Usuários" | CT-02, CT-04 | Coberto; ausência de `#li-users` e `#users` nos dois estados |
| A edição de papel gravado não muda: a aba "Usuários" continua lá | CT-05 | Coberto; aba e tabela de vínculos presentes na edição |
| Nome repetido também é um erro de validação que devolve o formulário | CT-03 | Coberto; mensagem "já está em uso" |

Achados e decisões:

| Achado | Decisão | Evidência |
|---|---|---|
| O critério fala em "erro 500" e a tela de demonstração roda em desenvolvimento, onde o Rails mostra a página de exceção em vez do redirecionamento que a produção faz | O cenário mede o status da resposta, que é 500 nos dois ambientes; a diferença é só a tela que o Rails desenha | `app/controllers/application_controller.rb:528-534`; captura antes com a página `NoMethodError in Roles#create` |
| A aba "Usuários" existe também para papéis de nível Pais e Aluno, que nunca a mostram, nem gravados | Os cenários usam os três níveis que têm a aba, que são os do defeito | `app/views/roles/_form.html.erb:5` |
| O formulário de papel novo não tem campo de vínculo de usuário, então nada é gravado nos cenários de erro | CT-03 roda uma validação que reprova antes de qualquer escrita | `app/models/role.rb:21` |

Contadores: 5 cenários, 5 cobertos, 5 verificados na tela, 0 não verificados, 0 critérios sem
cenário.

## Divergências contra o pedido

Nenhuma. Com a correção, o envio com validação reprovada devolve o formulário com a mensagem, e a
aba "Usuários" só aparece em papel gravado, como no formulário de papel novo.
