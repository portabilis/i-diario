# Roteiro E2E: filtro de usuários na aba "Usuários" do papel sem unidade

## Contexto

A edição de um papel (`/permissoes/:id/editar`) tem a aba "Usuários", com a tabela de vínculos do
papel e dois campos de filtro, "Nome" e "Unidade", mais os botões "Filtrar" e "Limpar".

O filtro do JS (`app/assets/javascripts/views/roles/form.js`) monta a URL da edição com os dois
parâmetros sempre presentes, inclusive vazios, e o controller aplica o filtro de unidade pelo valor
recebido.
O scope `UserRole.unity_name` faz `joins(:unity)`, um INNER JOIN: vínculo com `unity_id` nulo cai
fora do resultado, e é justamente o caso dos papéis que não exigem unidade (Administrador).
Com o campo "Unidade" vazio, o vínculo sem unidade desaparece da lista, e a tela mostra
"Exibindo 0 à 0 de 0 no total" mesmo com o usuário aparecendo na lista sem filtro.
O botão "Limpar" manda os dois campos vazios e cai no mesmo defeito.

Oráculo: o contador `#page_entries_info` do painel da aba e as linhas de `#user-roles`, com o nome do
usuário lido da própria tabela antes do filtro.
A tela com o defeito mostra "Exibindo 0 à 0 de 0 no total" e nenhuma linha; a tela corrigida lista o
vínculo filtrado e, depois de "Limpar", volta à lista completa do papel.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Usuário com permissão de alteração em papéis: sem ela a listagem não oferece o link "Editar"
- Ao menos um papel gravado cuja aba "Usuários" tenha vínculo sem unidade, e um usuário desse
  vínculo cujo nome tenha uma palavra sem acento, que é o termo do filtro: a base de demonstração
  tem vários, e o cenário escolhe o primeiro da listagem que atenda aos dois

## Cenários

### Caso feliz

#### CT-01: filtro por nome com o campo Unidade vazio lista o vínculo sem unidade

- **Dado que** a aba "Usuários" de um papel com vínculo sem unidade está aberta
- **Quando** o usuário digita no campo "Nome" uma palavra do nome de um desses vínculos, deixa
  "Unidade" vazio e clica em "Filtrar"
- **Então** a tabela mostra o vínculo filtrado e o contador deixa de ser "0 à 0 de 0"

Oráculo: o contador `#page_entries_info` do painel depois do filtro e a linha do usuário escolhido em
`#user-roles`. Com o defeito o contador fica em "0 à 0 de 0" e a tabela vem sem linha nenhuma; o
filtro por nome não restringe nada além do próprio nome, então a linha escolhida aparece nos dois
casos em que o defeito não está presente.

**Detalhes Técnicos:**
- URL: `/permissoes`, link "Editar" da linha do papel; a aba "Usuários" abre pela URL de edição com
  `?active_permissions_tab=false&active_users_tab=true`
- Seletor do nome: `#user_name`; o botão `#filter_user_roles` só sai de `disabled` com o evento
  `keyup`, então o texto é digitado tecla a tecla, como a pessoa faz
- Seletor do filtro: `#filter_user_roles`; o clique navega para a URL da edição com `user_name`,
  `unity_name`, `active_permissions_tab` e `active_users_tab`, e a espera é pela URL com o
  `user_name` digitado
- Asserções: `#unity_name` com valor vazio, `#user-roles tr` com ao menos uma linha, a linha do
  usuário escolhido presente e `#page_entries_info` diferente de "Exibindo 0 à 0 de 0 no total"

#### CT-02: botão "Limpar" devolve a lista completa do papel

- **Dado que** a aba "Usuários" de um papel com vínculo sem unidade está aberta, com o contador
  mostrando o total de vínculos do papel
- **Quando** o usuário clica em "Limpar"
- **Então** a tela volta com os dois campos vazios e a lista completa, com o mesmo total de antes

Oráculo: o texto de `#page_entries_info` depois do "Limpar" comparado com o de antes, e a presença
das linhas de `#user-roles`. Com o defeito o contador vira "0 à 0 de 0" e a tabela vem vazia; com a
correção o contador repete o total do papel.

**Detalhes Técnicos:**
- URL: `/permissoes/:id/editar?active_permissions_tab=false&active_users_tab=true`
- Seletor do botão: `#clean_filter`; o clique navega para a URL da edição com os dois campos vazios,
  e a espera é pela URL com `user_name` vazio e o parâmetro `unity_name` presente
- Asserções: `#user_name` e `#unity_name` com valor vazio, `#user-roles tr` com ao menos uma linha e
  `#page_entries_info` com o mesmo texto do estado anterior ao "Limpar"

## Autovalidação do roteiro

Contadores: 2 critérios de aceite no pedido (filtrar por nome em papel sem unidade e limpar o
filtro), 2 `CT` escritos, 2 cobertos, 0 lacunas, 0 divergências contra o pedido.

| Critério do pedido | `CT` | Situação |
| --- | --- | --- |
| Filtrar por nome no papel sem unidade devolve o usuário listado, e não "0 de 0" | CT-01 | coberto |
| "Limpar" devolve a lista do papel | CT-02 | coberto |

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O pedido não cita o botão "Limpar"; a análise do defeito cita, e ele passa pelo mesmo caminho do filtro vazio | virou `CT-02` | `app/assets/javascripts/views/roles/form.js:72-77` (`goToEditPath` com os dois campos vazios) |
| O filtro de nome compara `users.fullname` com o termo transliterado, e o nome gravado mantém o acento | o cenário escolhe uma palavra sem acento do nome, e a escolha é feita pela tela, não por dado fixo | `app/models/user_role.rb:24-29` |
| O botão "Filtrar" só sai de `disabled` com `keyup`, e o `fill` do Playwright não dispara `keyup` | o spec digita tecla a tecla | `app/assets/javascripts/views/roles/form.js:22-42` |
| Papel sem aba "Usuários" (nível Pais e Aluno) não tem `#user-roles` | o cenário percorre a listagem até achar um papel com a tabela e um vínculo sem unidade | `app/views/roles/_users.html.erb` e `spec/e2e/role_validation_error.spec.js:96-118` |
