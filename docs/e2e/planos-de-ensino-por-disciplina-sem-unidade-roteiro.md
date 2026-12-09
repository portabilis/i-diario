# Roteiro E2E: planos de ensino por disciplina com o perfil sem unidade

## Contexto

A listagem, a visualização e o PDF de planos de ensino por disciplina (`DisciplineTeachingPlansController#index` e `#show`) montam as opções da tela a partir do perfil do seletor de contexto.
Para o professor, `set_options_by_user` chama `TeacherClassroomAndDisciplineFetcher.fetch!` com a unidade e o ano letivo do perfil, e o service devolve nulo quando a unidade está em branco; a leitura seguinte do retorno estoura com `NoMethodError`, que o `rescue_from` de `ApplicationController` (`error_generic`) converte, fora do development, em volta ao Início com o aviso genérico de erro - e não no aviso que diz o que corrigir.

O estado do defeito é o perfil com turma e sem unidade.
O seletor de contexto não deixa gravar esse estado (`app/forms/current_role_form.rb` exige unidade para administrador, servidor e professor); ele só aparece quando a unidade some do banco depois de ter sido escolhida, porque `User#current_unity` resolve a unidade por `Unity.find_by_id` sobre o `default_scope { kept }` e cai no vínculo do papel quando não a encontra.

Hoje a listagem, a visualização e o PDF pedem a unidade com o guard `require_current_unity`, no mesmo formato do guard da turma que a listagem já tinha: volta ao Início com o aviso pedindo a seleção no seletor de contexto, em vez de chegar à leitura da unidade.
A visualização gera o PDF pela mesma ação: o guard a alcança antes de o plano ser renderizado.

Telas envolvidas:

- **Planos de ensino por disciplina** (`/planos-de-ensino-por-disciplina`), a listagem com o filtro e a tabela de planos (view `app/views/discipline_teaching_plans/index.html.erb`).
- **Visualização do plano** (`/planos-de-ensino-por-disciplina/:id`), o plano aberto a partir do link da linha da listagem (view `app/views/discipline_teaching_plans/show.html.erb`).
- **PDF do plano** (`/planos-de-ensino-por-disciplina/:id.pdf`): a ação grava o arquivo em `public/relatorios` e redireciona para ele (`ApplicationController#send_pdf`).
- **Início** (`/`), a página para onde o guard redireciona, com o aviso no bloco `#flash-messages` do layout.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Perfil do usuário com unidade, ano letivo e turma escolhidos.
  Na base de demonstração: Escola Portabilis, 2026, 6º Ano 1 - M.
- Um plano de ensino na listagem do perfil, para a visualização e o PDF: a base de demonstração tem 1, e o spec lê o link da linha em vez de fixar o identificador.
- Para o cenário de defeito, um perfil com turma e sem unidade.
  Esse estado não é alcançável pela tela, e o motivo está na autovalidação abaixo.

O cenário de defeito leria o perfil do banco (`users.current_unity_id`), que é coluna de usuário e não de sessão: se um dia for executável, o arquivo precisa ler o perfil no começo e devolvê-lo no fim, inclusive quando a asserção falha.
Os cenários de controle não escrevem nada: só navegam.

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

#### CT-03: visualização com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre o plano de ensino pelo link da linha da listagem
- **Então** a visualização responde 200, é a própria visualização, com o formulário do plano e os conteúdos dele, e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: o `href` da linha de `#resources-tbody` que casa `/planos-de-ensino-por-disciplina/<id>`, sem o `.pdf`, o `/copiar` e o `/editar`
- Oráculo: status 200; título `Planos de ensino por disciplina`; `location.pathname` igual ao link da linha; `form.smart-form` visível e com o rótulo `Conteúdos`; nenhum aviso de contexto
- Teto de 15 s para a primeira linha da listagem, que é a navegação mais pesada do cenário
- Conferido em tela na base de demonstração: a visualização do plano 24 abre com os conteúdos preenchidos

#### CT-05: PDF da visualização com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário pede o PDF do plano pelo link da linha da listagem
- **Então** a resposta é o arquivo do plano, e não o Início

**Detalhes Técnicos:**

- Caminho: o `href` da linha que casa `/planos-de-ensino-por-disciplina/<id>.pdf`
- Oráculo: status 200; `content-type` com `application/pdf`; os cinco primeiros bytes são `%PDF-`; o arquivo tem mais de 1000 bytes
- A ação não devolve o PDF no corpo: ela grava o arquivo em `public/relatorios` e redireciona para ele, por isso o pedido sai de dentro da página (`fetch` no `page.evaluate`), que segue o redirecionamento com a sessão do navegador
- O `page.request` do Playwright fica pendurado no arquivo estático até o teto do cenário, e por isso não é usado aqui
- Conferido em tela na base de demonstração: o PDF do plano 24 sai com `%PDF-1.3`, 7,4 KB
- O arquivo que a ação grava fica em `public/relatorios`, que é ignorado pelo git

### Perfil sem unidade (caso do defeito, não verificável na tela)

#### CT-02: listagem com o perfil sem unidade

- **Dado que** o perfil do usuário está com turma e sem unidade
- **Quando** o usuário abre os planos de ensino por disciplina
- **Então** a requisição termina no Início, com o aviso pedindo a unidade no seletor de contexto

**Detalhes Técnicos:**

- Caminho: `/planos-de-ensino-por-disciplina`, com o perfil sem unidade e com turma
- Oráculo: título `Início`; `location.pathname` igual a `/`; `#flash-messages .alert-danger` com `É necessário vincular uma unidade ao perfil atual para acessar esse cadastro`
- O redirect é 302 e a navegação segue até o Início, então o status da resposta final é 200
- Não verificado: nenhum caminho de tela grava o perfil sem unidade sem zerar o perfil inteiro (ver autovalidação)

#### CT-04: visualização com o perfil sem unidade

- **Dado que** o perfil do usuário está com turma e sem unidade
- **Quando** o usuário abre o plano de ensino pelo link da linha da listagem
- **Então** a requisição termina no Início, com o aviso pedindo a unidade no seletor de contexto

**Detalhes Técnicos:**

- Caminho: o mesmo link da visualização do CT-03, com o perfil sem unidade
- Oráculo: os mesmos do CT-02, aplicados à visualização
- Não verificado pelo mesmo motivo do CT-02

#### CT-06: PDF da visualização com o perfil sem unidade

- **Dado que** o perfil do usuário está com turma e sem unidade
- **Quando** o usuário pede o PDF do plano
- **Então** a requisição termina no Início, com o aviso pedindo a unidade, em documento HTML, no lugar do arquivo

**Detalhes Técnicos:**

- Caminho: o mesmo link do PDF do CT-05, com o perfil sem unidade
- Oráculo: status 200; `location.pathname` igual a `/`; `content-type` com `text/html`; o aviso de unidade no bloco `#flash-messages` do documento devolvido
- Não verificado pelo mesmo motivo do CT-02

## Autovalidação do roteiro

Cobertura: 6 cenários para 4 critérios do pedido.
Os critérios são "com o perfil com turma e sem unidade, a listagem de planos de ensino por disciplina volta ao Início com o aviso da unidade em vez de estourar", o mesmo para a visualização e para o PDF, e o controle de que o guard não custa a tela de quem tem o perfil completo.
O CT-01, o CT-03 e o CT-05 exercitam o controle, nas três requisições; o CT-02, o CT-04 e o CT-06 exercitam o defeito em cada uma delas.
Aderência: cada cenário rastreia até um dos quatro critérios, e nenhum deles testa outra coisa.
Navegabilidade: as três telas foram abertas na tela do run antes de virarem spec (CT-01, CT-03 e CT-05 executáveis; CT-02, CT-04 e CT-06 dependem de um estado de perfil que a tela não alcança).

| Achado | Decisão | Evidência |
|---|---|---|
| Nenhum caminho de tela deixa o perfil com turma e sem unidade | Os três cenários do defeito entram como **não verificáveis**, escritos com `test.fixme()`; a lacuna fica declarada aqui e no spec | O seletor de perfil exige unidade para administrador, servidor e professor e grava `current_unity_id` a partir da unidade escolhida (`app/forms/current_role_form.rb`); o estado só aparece quando a unidade some do banco depois de escolhida, porque `User#current_unity` resolve por `Unity.find_by_id` (com `default_scope -> { kept }`) e cai no vínculo do papel (`app/models/user.rb`, `app/models/unity.rb`). O único caminho de tela que zera a unidade do perfil é editar o vínculo de papel do próprio usuário na tela de papéis: `UserRole#update_current_user_role_id` chama `User#set_current_user_role!`, que zera o perfil inteiro (unidade, ano, turma, disciplina) em `User#clear_allocation` (`app/models/user_role.rb`, `app/models/user.rb`). Esse caminho não é usado aqui: a base de demonstração é a mesma das fases seguintes do card, o perfil zerado é o do usuário que todos os outros specs do E2E usam, e restaurá-lo exige refazer o contexto pela tela, sem garantia de devolver disciplina, professor e área que outros specs leem |
| A sessão do professor do E2E não abre estas telas na base de demonstração | O defeito é conferido no perfil do administrador, que é o que a base tem para esta tela; o caminho do professor fica coberto pelo spec de controller que reproduz o defeito | A listagem autoriza `@discipline_teaching_plans` e a política pede a permissão `discipline_teaching_plans` (`app/policies/application_policy.rb`), que o papel semeado pelo `rake e2e:seed` não tem: ele concede só as permissões de avaliação conceitual (`app/services/e2e_teacher_seeder.rb`). Aberta com a sessão do professor, a tela volta ao Início com `Você não possui permissão para realizar esta ação.` |
| A tela já é aberta por outro spec, o do contrato do id da opção em branco do select2 | O roteiro e o spec desta correção são próprios: aquele cobre o filtro do select2, e este cobre o guard de contexto, com outro oráculo | `spec/e2e/select2_empty_option_sentinel.spec.js` (CT-04) abre a mesma listagem para conferir o filtro em branco |
| O aviso de contexto poderia se confundir com os avisos que a base de demonstração já mostra | O oráculo recorta a lista de `#flash-messages .alert-danger` pelo texto do aviso de unidade, e os controles exigem a lista vazia | No run, as telas abrem com o aviso da integração com o i-Educar, que não é do bloco de contexto |
| Sem o guard a requisição também termina no Início, então caminho e título não separam os dois estados | O oráculo dos cenários de defeito combina três sinais: o caminho final `/`, o título `Início` e o texto do aviso, que é o único que difere | O `rescue_from` de `ApplicationController` (`error_generic`) já devolvia a requisição ao Início, com o aviso genérico de erro no lugar do aviso da unidade |
| O PDF não chega no corpo da ação | O pedido do PDF sai de dentro da página, que segue o redirecionamento para `public/relatorios` com a sessão do navegador, e o oráculo é o arquivo: `%PDF-`, `application/pdf` e tamanho | `ApplicationController#send_pdf` grava o arquivo e responde `redirect_to name` (`app/controllers/application_controller.rb`); o `page.request.get` do Playwright não conclui a leitura do arquivo estático e estoura o teto de 60 s do cenário |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| `new`, `create`, `edit` e `update` com o perfil sem unidade | São o mesmo guard e o mesmo estado dos cenários de defeito, e a tela de criação depende de um perfil sem unidade para abrir; a cobertura é a do spec de controller do mesmo controller |
| Perfil com turma apontando para unidade descartada no banco | Exige descartar dado da base de demonstração, que as fases seguintes do card usam; é o mesmo estado dos cenários de defeito |
| PDF da listagem e as telas de área de conhecimento | Não pertencem a esta tela: a listagem de área de conhecimento e a de planos de aula estão no roteiro `planos-de-ensino-e-de-aula-sem-unidade-roteiro.md` |

## Divergências contra o critério de aceite

Nenhuma no que foi verificado.
Com o perfil completo a listagem continua abrindo com a unidade e a turma do perfil, a visualização abre o plano com os conteúdos dele e o PDF sai como arquivo, sem nenhum aviso de contexto.
O comportamento do guard com o perfil sem unidade não foi verificado em tela, porque nenhum caminho da tela leva o perfil a esse estado; a reprodução do defeito e o conserto estão cobertos pelo spec de controller, e a conferência em tela fica para o QA de staging, com um perfil de verdade nesse estado.
