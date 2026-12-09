# Roteiro E2E: listagem de avaliações complementares com o perfil sem turma

## Contexto

A listagem de avaliações complementares (`/diario-de-avaliacoes-complementares`, view `app/views/complementary_exams/index.html.erb`) monta o filtro padrão a partir da turma e da disciplina do perfil: `set_filters` (`app/controllers/complementary_exams_controller.rb`) completa `params[:filter][:by_classroom_id]` e `params[:filter][:by_discipline_id]` com `current_user_classroom` e `current_user_discipline` quando a URL não os traz.
`ApplicationController` delega os dois com `allow_nil: true`, e as associações do usuário (`belongs_to :classroom, foreign_key: :current_classroom_id` e `:discipline`) ficam nulas quando ele não tem turma ou disciplina ativa no perfil.
Com o valor nulo, `current_user_classroom.id` levanta `NoMethodError`, e a tela responde com a página de exceção em vez da listagem.
O segundo ponto do mesmo caminho é `set_options_by_user`, que monta `[current_user_classroom]` e `[current_user_discipline]`: com o valor nulo a lista fica `[nil]`, e `fetch_complementary_exams` estoura no `map(&:id)` dela.

O conserto navega com segurança nos dois pontos (`&.id` e `.compact`), e o filtro passa a abrir em branco: quem não tem turma vê a listagem vazia, e quem tem continua vendo o mesmo valor de antes.

**Oráculo:** o HTML renderizado em `/diario-de-avaliacoes-complementares`. Com o defeito, a resposta é a página de exceção do Rails (`NoMethodError` em `set_filters`, linha 344) e não existe `table#resources`; com o conserto, a tabela renderiza, o filtro de turma vem em branco e o rodapé mostra o total.
O par antes x depois publicado no card usa o mesmo oráculo.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run e sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- O usuário do `.env.e2e` da base demo é administrador com turma (6º Ano 1 - M, 2026), disciplina (Ciências) e professor assumido no perfil. É esse perfil que o CT-01 usa.
- O estado do defeito é o perfil **sem turma corrente e com o professor assumido mantido**. Ele não é alcançável pela tela: em "Alterar perfil" a turma em branco é oferecida ao administrador (a lista de turmas leva uma opção vazia), mas o formulário limpa o professor assumido junto com a turma (`CurrentRoleForm#user_attributes`), e sem professor o `require_current_teacher` devolve para a tela inicial antes de a listagem ser montada.
  Na base demo a turma do perfil só desaparece quando o vínculo é removido pela sincronização (`User#current_classroom` zera `current_classroom_id` quando a turma não existe mais) ou pelo sincronizador de turmas, e o spec não cria nem apaga esse dado.
  Por isso o CT-02 fica em `test.fixme`, e a linha do rastro é coberta no nível de unidade por `spec/controllers/complementary_exams_controller_spec.rb`.
  O par de capturas do card foi feito com o perfil nesse estado, aplicado no banco de desenvolvimento do run e devolvido ao valor original em seguida.

## Cenários

### Caminho que continua funcionando

#### CT-01: com turma e disciplina no perfil, o filtro padrão da listagem vem preenchido
- **Dado que** o perfil do usuário tem turma e disciplina
- **Quando** a listagem de avaliações complementares é aberta sem filtro na URL
- **Então** a tabela renderiza, o filtro de turma mostra a turma do perfil, o de disciplina mostra a disciplina do perfil e o rodapé informa o total

**Detalhes Técnicos:**
- URL: `/diario-de-avaliacoes-complementares`
- Perfil lido em qualquer tela do app: `input[name="user[current_classroom_id]"]` e `input[name="user[current_discipline_id]"]` (os campos escondidos do seletor de perfil do layout)
- Seletores: `table#resources`, `#filter_by_classroom_id`, `#filter_by_discipline_id`, `#page_entries_info`
- Asserção: o título da página é "Diário de avaliações complementares", a tabela está visível, os dois filtros têm o valor do perfil e o rodapé casa com `de <n> no total`
- A página de exceção do Rails (`500`) reprova o cenário, porque `table#resources` não existe nela
- Sem turma ou sem disciplina no perfil, o cenário é pulado com a mensagem da pré-condição: é o estado do CT-02, não o dele

### Defeito

#### CT-02: sem turma no perfil, a listagem abre vazia em vez da página de exceção
- **Dado que** o perfil do usuário está sem turma corrente e mantém o professor assumido
- **Quando** a listagem de avaliações complementares é aberta sem filtro na URL
- **Então** a tabela renderiza com o filtro de turma em branco e o rodapé informa `de 0 no total`

**Detalhes Técnicos:**
- URL: `/diario-de-avaliacoes-complementares`
- Seletores: `table#resources`, `#filter_by_classroom_id`, `#page_entries_info`
- Asserção: o título da página é o da listagem, a tabela está visível, o filtro de turma está vazio e o total é zero
- Estado não alcançável pela tela nesta base (ver Pré-requisitos): o cenário fica em `test.fixme`
- Verificado na tela com o perfil nesse estado aplicado no banco do run: com o código da base a resposta é a página de exceção `NoMethodError ... undefined method 'id' for nil:NilClass` em `set_filters` (linha 344), e com o conserto é a tabela com "Nenhum registro encontrado" e `Exibindo 0 à 0 de 0 no total`

## Autovalidação do roteiro

Critérios de aceite do defeito e cobertura:

| Critério | Cenários |
| --- | --- |
| Sem turma para filtrar, a listagem abre vazia em vez de estourar | CT-02 |
| O filtro padrão continua vindo do perfil de quem tem turma e disciplina | CT-01 |
| A tela não muda para quem tem turma e disciplina no perfil | CT-01 |

Contadores: 3 critérios, 2 cenários, 0 cenários sem critério, 1 cenário não verificável pela tela (CT-02), 0 lacunas de tela.

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O estado do defeito não é alcançável pelo seletor de perfil: com a turma em branco o formulário limpa o professor assumido, e `require_current_teacher` devolve para a tela inicial | CT-02 entra como não verificável (`test.fixme`), e a prova da linha do rastro fica com o spec de controller; o par de capturas do card foi feito com o estado aplicado no banco do run | `app/forms/current_role_form.rb:44-64`, `app/controllers/application_controller.rb:264-270`, verificado na tela: com a turma em branco no perfil a listagem redireciona para `/` com "É necessário vincular um professor ao usuário atual para acessar esse cadastro" |
| A base demo não tem nenhuma avaliação complementar, então a listagem de sucesso é sempre vazia | Aceito: o oráculo é a tabela renderizada, o filtro de turma em branco e o total zero, e não a presença de linhas | consulta em `complementary_exams` do tenant demo do run: nenhum registro |
| O defeito tem dois pontos no mesmo caminho (`set_options_by_user` e `set_filters`), e o segundo só aparece depois do primeiro | Um cenário cobre os dois: no estado do CT-02 a requisição passa pelos dois pontos antes de renderizar | `app/controllers/complementary_exams_controller.rb:9-10` (a ordem das chamadas no `index`) |
