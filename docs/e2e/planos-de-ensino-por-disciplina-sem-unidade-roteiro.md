# Roteiro E2E: planos de ensino por disciplina com o perfil sem unidade

## Contexto

A listagem de planos de ensino por disciplina (`DisciplineTeachingPlansController#index`) monta as opções da tela a partir do perfil do seletor de contexto.
Para o professor, `set_options_by_user` chama `TeacherClassroomAndDisciplineFetcher.fetch!` com a unidade e o ano letivo do perfil, e o service devolve nulo quando a unidade está em branco; a leitura seguinte do retorno estoura com `NoMethodError`, que o `rescue_from` de `ApplicationController` (`error_generic`) converte, fora do development, em volta ao Início com o aviso genérico de erro - e não no aviso que diz o que corrigir.

O estado do defeito é o perfil com turma e sem unidade.
O seletor de contexto não deixa gravar esse estado (`app/forms/current_role_form.rb` exige unidade para administrador, servidor e professor); ele só aparece quando a unidade some do banco depois de ter sido escolhida, porque `User#current_unity` resolve a unidade por `Unity.find_by_id` sobre o `default_scope { kept }` e cai no vínculo do papel quando não a encontra.

Hoje a listagem pede a unidade com o guard `require_current_unity`, no mesmo formato do guard da turma que ela já tinha: volta ao Início com o aviso pedindo a seleção no seletor de contexto, em vez de chegar à leitura da unidade.

Telas envolvidas:

- **Planos de ensino por disciplina** (`/planos-de-ensino-por-disciplina`), a listagem com o filtro e a tabela de planos (view `app/views/discipline_teaching_plans/index.html.erb`).
- **Início** (`/`), a página para onde o guard redireciona, com o aviso no bloco `#flash-messages` do layout.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Perfil do usuário com unidade, ano letivo e turma escolhidos.
  Na base de demonstração: Escola Portabilis, 2026, 6º Ano 1 - M.
- Para o cenário de defeito, um perfil com turma e sem unidade.
  Esse estado não é alcançável pela tela, e o motivo está na autovalidação abaixo.

O cenário de defeito leria o perfil do banco (`users.current_unity_id`), que é coluna de usuário e não de sessão: se um dia for executável, o arquivo precisa ler o perfil no começo e devolvê-lo no fim, inclusive quando a asserção falha.
O cenário de controle não escreve nada: só navega.

## Cenários

### Perfil completo (controle)

#### CT-01: listagem com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre os planos de ensino por disciplina
- **Então** a tela responde 200, é a própria listagem, o cabeçalho traz a unidade e a turma do perfil e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: `/planos-de-ensino-por-disciplina`
- Oráculo: status 200; título `Planos de ensino por disciplina`; `form.filterable_search_form` e `#resources` visíveis; `#page_entries_info` com o total; `window.state.current_unity` e `window.state.current_classroom` preenchidos; nenhum aviso de contexto em `#flash-messages .alert-danger`
- A base de demonstração tem avisos próprios na tela (a integração com o i-Educar), por isso o oráculo recorta a lista de avisos pelo texto do aviso de unidade
- Conferido em tela na base de demonstração: a listagem abre para o perfil com unidade e turma

### Perfil sem unidade (caso do defeito, não verificável na tela)

#### CT-02: listagem com o perfil sem unidade

- **Dado que** o perfil do usuário está com turma e sem unidade
- **Quando** o usuário abre os planos de ensino por disciplina
- **Então** a requisição termina no Início, com o aviso pedindo a unidade no seletor de contexto

**Detalhes Técnicos:**

- Caminho: `/planos-de-ensino-por-disciplina`, com o perfil sem unidade e com turma
- Oráculo: título `Início`; `location.pathname` igual a `/`; `#flash-messages .alert-danger` com `É necessário vincular uma unidade ao perfil atual para acessar esse cadastro`
- O redirect é 302 e a navegação segue até o Início, então o status da resposta final é 200
- Não verificado: nenhum caminho de tela grava o perfil sem unidade (ver autovalidação)
- O defeito da issue é o do perfil de professor, que é quem chama `TeacherClassroomAndDisciplineFetcher.fetch!`; a sessão do professor do E2E não abre esta listagem na base de demonstração, e o motivo está na autovalidação

## Autovalidação do roteiro

Cobertura: 2 cenários para 2 critérios do pedido.
O critério da issue é "com o perfil com turma e sem unidade, a listagem de planos de ensino por disciplina volta ao Início com o aviso da unidade em vez de estourar"; o outro é o controle de que o guard não custa a tela de quem tem o perfil completo.
O CT-02 exercita o primeiro e o CT-01 o segundo.
Aderência: os 2 cenários rastreiam até um dos dois critérios, e nenhum deles testa outra coisa.
Navegabilidade: as duas telas foram abertas na tela do run antes de virarem spec (CT-01 executável; CT-02 depende de um estado de perfil que a tela não alcança).

| Achado | Decisão | Evidência |
|---|---|---|
| Nenhum caminho de tela deixa o perfil com turma e sem unidade | CT-02 entra como **não verificável**, escrito com `test.fixme()`; a lacuna fica declarada aqui e no spec | O seletor de perfil exige unidade para administrador, servidor e professor e grava `current_unity_id` a partir da unidade escolhida (`app/forms/current_role_form.rb`); o estado só aparece quando a unidade some do banco depois de escolhida, porque `User#current_unity` resolve por `Unity.find_by_id` (com `default_scope -> { kept }`) e cai no vínculo do papel (`app/models/user.rb`, `app/models/unity.rb`). Descartar uma unidade da base de demonstração é escrito destrutivo, e as fases seguintes usam o mesmo banco |
| A sessão do professor do E2E não abre esta listagem na base de demonstração | O defeito é conferido no perfil do administrador, que é o que a base tem para esta tela; o caminho do professor fica coberto pelo spec de controller que reproduz o defeito | A listagem autoriza `@discipline_teaching_plans` e a política pede a permissão `discipline_teaching_plans` (`app/policies/application_policy.rb`), que o papel semeado pelo `rake e2e:seed` não tem: ele concede só as permissões de avaliação conceitual (`app/services/e2e_teacher_seeder.rb`). Aberta com a sessão do professor, a tela volta ao Início com `Você não possui permissão para realizar esta ação.` |
| A tela já é aberta por outro spec, o do contrato do id da opção em branco do select2 | O roteiro e o spec desta correção são próprios: aquele cobre o filtro do select2, e este cobre o guard de contexto, com outro oráculo | `spec/e2e/select2_empty_option_sentinel.spec.js` (CT-04) abre a mesma listagem para conferir o filtro em branco |
| O aviso de contexto poderia se confundir com os avisos que a base de demonstração já mostra | O oráculo recorta a lista de `#flash-messages .alert-danger` pelo texto do aviso de unidade, e o controle CT-01 exige a lista vazia | No run, a listagem abre com o aviso da integração com o i-Educar, que não é do bloco de contexto |
| Sem o guard a requisição também termina no Início, então caminho e título não separam os dois estados | O oráculo do cenário de defeito combina três sinais: o caminho final `/`, o título `Início` e o texto do aviso, que é o único que difere | O `rescue_from` de `ApplicationController` (`error_generic`) já devolvia a requisição ao Início, com o aviso genérico de erro no lugar do aviso da unidade |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| `new`, `create`, `edit` e `update` com o perfil sem unidade | São o mesmo guard e o mesmo estado do CT-02, e a tela de criação depende de um perfil sem unidade para abrir; a cobertura é a do spec de controller do mesmo controller |
| Perfil com turma apontando para unidade descartada no banco | Exige descartar dado da base de demonstração, que as fases seguintes do card usam; é o mesmo estado do CT-02 |
| Outras listagens que leem a unidade do professor sem guarda (planos de aula por área de conhecimento, planos de aula por disciplina) | Fora do escopo do card |

## Divergências contra o critério de aceite

Nenhuma no que foi verificado.
Com o perfil completo a listagem continua abrindo com a unidade e a turma do perfil, e nenhum aviso de contexto aparece.
O comportamento do guard com o perfil sem unidade não foi verificado em tela, porque nenhum caminho da tela leva o perfil a esse estado; a reprodução do defeito e o conserto estão cobertos pelo spec de controller, e a conferência em tela fica para o QA de staging, com um perfil de verdade nesse estado.
