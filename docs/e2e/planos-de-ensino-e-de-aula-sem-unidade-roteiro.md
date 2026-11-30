# Roteiro E2E: planos de ensino e de aula por área de conhecimento e planos de aula por disciplina com o perfil sem unidade

## Contexto

As listagens de planos de ensino por área de conhecimento (`KnowledgeAreaTeachingPlansController#index`), de planos de aula por disciplina (`DisciplineLessonPlansController#index` e `#show`) e de planos de aula por área de conhecimento (`KnowledgeAreaLessonPlansController#index`) montam as opções da tela a partir do perfil do seletor de contexto.
Para o professor, `set_options_by_user` chama `TeacherClassroomAndDisciplineFetcher.fetch!` com a unidade e o ano letivo do perfil, e o service devolve nulo quando a unidade está em branco; a leitura seguinte do retorno (`[:classrooms]` ou `[:disciplines]`) estoura com `NoMethodError`, que o `rescue_from` de `ApplicationController` (`error_generic`) converte, fora do development, em volta ao Início com o aviso genérico de erro - e não no aviso que diz o que corrigir.

O estado do defeito é o perfil com turma e sem unidade.
O seletor de contexto não deixa gravar esse estado (`app/forms/current_role_form.rb` exige unidade para administrador, servidor e professor); ele só aparece quando a unidade some do banco depois de ter sido escolhida, porque `User#current_unity` resolve a unidade por `Unity.find_by_id` sobre o `default_scope { kept }` e cai no vínculo do papel quando não a encontra.

Hoje as quatro ações pedem a unidade com o guard `require_current_unity`, no mesmo formato do guard da turma que as listagens já tinham: volta ao Início com o aviso pedindo a seleção no seletor de contexto, em vez de chegar à leitura da unidade.
A listagem e a visualização de planos de ensino por disciplina, que fecham o mesmo grupo de telas, estão no roteiro `planos-de-ensino-por-disciplina-sem-unidade-roteiro.md`.

Telas envolvidas:

- **Planos de ensino por áreas de conhecimento** (`/planos-de-ensino-por-areas-de-conhecimento`), a listagem com o filtro e a tabela (view `app/views/knowledge_area_teaching_plans/index.html.erb`).
- **Planos de aula por disciplina** (`/planos-de-aulas-por-disciplina`), a listagem (view `app/views/discipline_lesson_plans/index.html.erb`), e a **visualização do plano** (`/planos-de-aulas-por-disciplina/:id`, view `app/views/discipline_lesson_plans/show.html.erb`).
- **Planos de aula por áreas de conhecimento** (`/planos-de-aula-por-areas-de-conhecimento`), a listagem (view `app/views/knowledge_area_lesson_plans/index.html.erb`).
- **Início** (`/`), a página para onde o guard redireciona, com o aviso no bloco `#flash-messages` do layout.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Perfil do usuário com unidade, ano letivo e turma escolhidos.
  Na base de demonstração: Escola Portabilis, 2026, 6º Ano 1 - M.
- Um plano de aula na listagem do perfil, para a visualização: a base de demonstração tem 1 em planos de aula por disciplina, e o spec lê o link da linha em vez de fixar o identificador.
- Para os cenários de defeito, um perfil com turma e sem unidade.
  Esse estado não é alcançável pela tela, e o motivo está na autovalidação abaixo.

Os cenários de defeito leriam o perfil do banco (`users.current_unity_id`), que é coluna de usuário e não de sessão: se um dia forem executáveis, o arquivo precisa ler o perfil no começo e devolvê-lo no fim, inclusive quando a asserção falha.
Os cenários de controle não escrevem nada: só navegam.

## Cenários

### Perfil completo (controle)

#### CT-01: planos de ensino por áreas de conhecimento com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre a listagem de planos de ensino por áreas de conhecimento
- **Então** a tela responde 200, é a própria listagem e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: `/planos-de-ensino-por-areas-de-conhecimento`
- Oráculo: status 200; título `Planos de ensino por áreas de conhecimento`; `#resources` visível; `#page_entries_info` com o total; nenhum aviso de contexto em `#flash-messages .alert-danger`
- A base de demonstração não tem plano para o ano do perfil nesta tela, e a listagem vazia continua sendo a listagem: o `#resources` existe e o contador diz `Exibindo 0 à 0 de 0 no total`
- A base de demonstração tem avisos próprios na tela (a integração com o i-Educar), por isso o oráculo recorta a lista de avisos pelo texto do aviso de unidade

#### CT-02: planos de aula por disciplina com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre a listagem de planos de aula por disciplina
- **Então** a tela responde 200, é a própria listagem e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: `/planos-de-aulas-por-disciplina`
- Oráculo: os mesmos do CT-01, com o título `Planos de aula por disciplina`
- A base de demonstração tem 1 plano nesta tela para o perfil

#### CT-03: planos de aula por áreas de conhecimento com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre a listagem de planos de aula por áreas de conhecimento
- **Então** a tela responde 200, é a própria listagem e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: `/planos-de-aula-por-areas-de-conhecimento`
- Oráculo: os mesmos do CT-01, com o título `Planos de aula por áreas de conhecimento`

#### CT-04: visualização de plano de aula por disciplina com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre o plano de aula pelo link da linha da listagem
- **Então** a visualização responde 200, é a própria visualização, com o formulário e a unidade temática do plano, e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: o `href` da linha de `#resources-tbody` que casa `/planos-de-aulas-por-disciplina/<id>`, sem o `/print` e o `/editar`
- Oráculo: status 200; título `Planos de aula por disciplina`; `location.pathname` igual ao link da linha; `form.smart-form` visível e com o rótulo `Unidade temática`; nenhum aviso de contexto
- Conferido em tela na base de demonstração: a visualização do plano 48 abre com a unidade temática preenchida

### Perfil sem unidade (caso do defeito, não verificável na tela)

#### CT-05: planos de ensino por áreas de conhecimento com o perfil sem unidade

- **Dado que** o perfil do usuário está com turma e sem unidade
- **Quando** o usuário abre a listagem de planos de ensino por áreas de conhecimento
- **Então** a requisição termina no Início, com o aviso pedindo a unidade no seletor de contexto

**Detalhes Técnicos:**

- Caminho: `/planos-de-ensino-por-areas-de-conhecimento`, com o perfil sem unidade e com turma
- Oráculo: título `Início`; `location.pathname` igual a `/`; `#flash-messages .alert-danger` com `É necessário vincular uma unidade ao perfil atual para acessar esse cadastro`
- O redirect é 302 e a navegação segue até o Início, então o status da resposta final é 200
- Não verificado: nenhum caminho de tela grava o perfil sem unidade sem zerar o perfil inteiro (ver autovalidação)

#### CT-06: planos de aula por disciplina com o perfil sem unidade

- **Dado que** o perfil do usuário está com turma e sem unidade
- **Quando** o usuário abre a listagem de planos de aula por disciplina
- **Então** a requisição termina no Início, com o aviso pedindo a unidade

**Detalhes Técnicos:**

- Caminho: `/planos-de-aulas-por-disciplina`, com o perfil sem unidade
- Oráculo: os mesmos do CT-05, aplicados a esta listagem
- Não verificado pelo mesmo motivo do CT-05

#### CT-07: planos de aula por áreas de conhecimento com o perfil sem unidade

- **Dado que** o perfil do usuário está com turma e sem unidade
- **Quando** o usuário abre a listagem de planos de aula por áreas de conhecimento
- **Então** a requisição termina no Início, com o aviso pedindo a unidade

**Detalhes Técnicos:**

- Caminho: `/planos-de-aula-por-areas-de-conhecimento`, com o perfil sem unidade
- Oráculo: os mesmos do CT-05, aplicados a esta listagem
- Não verificado pelo mesmo motivo do CT-05

#### CT-08: visualização de plano de aula por disciplina com o perfil sem unidade

- **Dado que** o perfil do usuário está com turma e sem unidade
- **Quando** o usuário abre o plano de aula pelo link da linha da listagem
- **Então** a requisição termina no Início, com o aviso pedindo a unidade

**Detalhes Técnicos:**

- Caminho: o mesmo link da visualização do CT-04, com o perfil sem unidade
- Oráculo: os mesmos do CT-05, aplicados à visualização
- Não verificado pelo mesmo motivo do CT-05

## Autovalidação do roteiro

Cobertura: 8 cenários para 8 critérios do pedido.
Os critérios são, para cada uma das quatro ações (três listagens e uma visualização), "com o perfil com turma e sem unidade, a tela volta ao Início com o aviso da unidade em vez de estourar", mais o controle de que o guard não custa a tela de quem tem o perfil completo.
O CT-01 a CT-04 exercitam o controle, uma ação cada; o CT-05 a CT-08 exercitam o defeito, na mesma ordem.
Aderência: cada cenário rastreia até um dos oito critérios, e nenhum deles testa outra coisa.
Navegabilidade: as quatro telas de controle foram abertas na tela do run antes de virarem spec; os quatro cenários do defeito dependem de um estado de perfil que a tela não alcança.

| Achado | Decisão | Evidência |
|---|---|---|
| Nenhum caminho de tela deixa o perfil com turma e sem unidade | Os quatro cenários do defeito entram como **não verificáveis**, escritos com `test.fixme()`; a lacuna fica declarada aqui e no spec | O seletor de perfil exige unidade para administrador, servidor e professor e grava `current_unity_id` a partir da unidade escolhida (`app/forms/current_role_form.rb`); o estado só aparece quando a unidade some do banco depois de escolhida, porque `User#current_unity` resolve por `Unity.find_by_id` (com `default_scope -> { kept }`) e cai no vínculo do papel (`app/models/user.rb`, `app/models/unity.rb`). O único caminho de tela que zera a unidade do perfil é editar o vínculo de papel do próprio usuário na tela de papéis: `UserRole#update_current_user_role_id` chama `User#set_current_user_role!`, que zera o perfil inteiro (unidade, ano, turma, disciplina) em `User#clear_allocation` (`app/models/user_role.rb`, `app/models/user.rb`). Esse caminho não é usado aqui: a base de demonstração é a mesma das fases seguintes do card, o perfil zerado é o do usuário que todos os outros specs do E2E usam, e restaurá-lo exige refazer o contexto pela tela, sem garantia de devolver disciplina, professor e área que outros specs leem |
| A sessão do professor do E2E não abre estas telas na base de demonstração | O defeito é conferido no perfil do administrador, que é o que a base tem para estas telas; o caminho do professor fica coberto pelos specs de controller que reproduzem o defeito | O papel semeado pelo `rake e2e:seed` concede só as permissões de avaliação conceitual (`app/services/e2e_teacher_seeder.rb`), e as políticas destas telas pedem as permissões de planos (`app/policies/application_policy.rb`) |
| A visualização de planos por área de conhecimento não tem registro no ano do perfil | Ela sai do roteiro e a lacuna fica declarada: os dados da base de demonstração têm 5 planos de ensino por área (2022 e 2025) e 10 planos de aula por área (2022, 2023 e 2025), nenhum no ano do perfil, e a listagem do perfil abre vazia | `knowledge_area_teaching_plans` e `knowledge_area_lesson_plans` no banco do tenant do run; a listagem filtra pelo ano do perfil (`window.state.current_school_year` = 2026) |
| A tela já é aberta por outro spec, o do filtro escalar das listagens | O roteiro e o spec desta correção são próprios: aquele cobre o filtro descartado, e este cobre o guard de contexto, com outro oráculo | `spec/e2e/filtro-escalar-listagens.spec.js` abre as três listagens para conferir o filtro |
| O aviso de contexto poderia se confundir com os avisos que a base de demonstração já mostra | O oráculo recorta a lista de `#flash-messages .alert-danger` pelo texto do aviso de unidade, e os controles exigem a lista vazia | No run, as telas abrem com o aviso da integração com o i-Educar, que não é do bloco de contexto |
| Sem o guard a requisição também termina no Início, então caminho e título não separam os dois estados | O oráculo dos cenários de defeito combina três sinais: o caminho final `/`, o título `Início` e o texto do aviso, que é o único que difere | O `rescue_from` de `ApplicationController` (`error_generic`) já devolvia a requisição ao Início, com o aviso genérico de erro no lugar do aviso da unidade |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| `new`, `create`, `edit` e `update` com o perfil sem unidade | São o mesmo guard e o mesmo estado dos cenários de defeito, e a tela de criação depende de um perfil sem unidade para abrir; a cobertura é a dos specs de controller dos mesmos controllers |
| Visualização de planos por área de conhecimento, com e sem unidade | Não há plano no ano do perfil para abrir pela listagem, e a visualização não é alcançável por caminho de tela; criar um plano é escrita na base de demonstração, que as fases seguintes usam |
| Perfil com turma apontando para unidade descartada no banco | Exige descartar dado da base de demonstração, que as fases seguintes do card usam; é o mesmo estado dos cenários de defeito |
| Listagem e visualização de planos de ensino por disciplina | Pertencem ao roteiro `planos-de-ensino-por-disciplina-sem-unidade-roteiro.md` |

## Divergências contra o critério de aceite

Nenhuma no que foi verificado.
Com o perfil completo as três listagens continuam abrindo com o filtro e a tabela, a visualização de plano de aula abre o plano com a unidade temática dele, e nenhuma das quatro telas mostra aviso de contexto.
O comportamento do guard com o perfil sem unidade não foi verificado em tela, porque nenhum caminho da tela leva o perfil a esse estado; a reprodução do defeito e o conserto estão cobertos pelos specs de controller, e a conferência em tela fica para o QA de staging, com um perfil de verdade nesse estado.
