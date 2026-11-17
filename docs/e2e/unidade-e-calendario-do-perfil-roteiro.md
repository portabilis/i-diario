# Roteiro E2E: unidade e calendário letivo do perfil nas telas de frequência e de notas

## Contexto

Cinco telas leem a unidade do perfil no começo da requisição: o diário de frequência, o formulário do registro de frequência, o formulário do registro de avaliações e as listagens do diário de avaliações e de avaliações.
O diário de frequência lê junto o calendário letivo do contexto.
Com o perfil sem unidade, cada uma dessas leituras caía em `nil` e a requisição terminava na página de exceção do Rails; no diário de frequência o mesmo acontece quando não há calendário letivo para a unidade e o ano do perfil.

Hoje as cinco telas passam por dois guards de contexto.
O primeiro pede a unidade, no mesmo formato do guard da turma que essas telas já tinham: volta ao Início com o aviso pedindo a seleção no seletor de contexto.
O segundo, só no diário de frequência, pede o calendário letivo da unidade e do ano do perfil.

Telas envolvidas:

- **Diário de frequência** (`/diario-de-frequencia/novo`), formulário de abertura da chamada (view `app/views/daily_frequencies/new.html.erb`).
- **Registro de frequência** (`/relatorios/registro-de-frequencia`), formulário do relatório (view `app/views/attendance_record_report/form.html.erb`).
- **Registro de avaliações numéricas** (`/relatorios/registro-de-avaliacoes`), formulário do relatório (view `app/views/exam_record_report/form.html.erb`).
- **Diário de avaliações** (`/diario-de-avaliacoes`), listagem das avaliações lançadas (view `app/views/daily_notes/index.html.erb`).
- **Avaliações numéricas** (`/avaliacoes`), listagem das avaliações da turma (view `app/views/avaliations/index.html.erb`).
- **Início** (`/`), a página para onde os dois guards redirecionam, com o aviso no bloco `#flash-messages` do layout.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run, com a base de demonstração (`demo.localhost`).
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- Perfil do usuário com unidade, ano letivo, turma, professor e disciplina escolhidos.
  Na base de demonstração: Escola Portabilis, 2026, 6º Ano 1 - M, com professor e disciplina no perfil.
- Para os cenários de defeito, um perfil sem unidade e um perfil com unidade e sem calendário letivo para o ano.
  Nenhum dos dois estados é alcançável pela tela, e o motivo está na autovalidação abaixo.

Os cenários de defeito leem o perfil do banco (`users.current_unity_id`), que é coluna de usuário e não de sessão: se algum dia forem executáveis, o arquivo precisa ler o perfil no começo e devolvê-lo no fim, inclusive quando a asserção falha.
Os cenários de controle não escrevem nada: só navegam.

## Cenários

### Perfil completo (controle)

Os cinco cenários abaixo são o controle de que os dois guards não custam a tela de quem tem o perfil inteiro: é o estado em que a maior parte das requisições acontece, e um guard largo demais tiraria a tela de todo mundo.

#### CT-01: diário de frequência com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre o diário de frequência
- **Então** a tela responde 200, é a do diário de frequência e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: `/diario-de-frequencia/novo`
- Oráculo: status 200; título `Diário de frequência`; `form#new_daily_frequency` visível; `window.state.current_unity`, `window.state.current_school_year` e `window.state.current_classroom` preenchidos; nenhum dos dois avisos de contexto em `#flash-messages .alert-danger`
- A base de demonstração tem avisos próprios na tela do diário (a integração com o i-Educar e a falta de regra de avaliação da turma), por isso o oráculo recorta a lista de avisos pelo texto dos dois avisos de contexto

#### CT-02: registro de frequência com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre o formulário do registro de frequência
- **Então** a tela responde 200, é a do relatório e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: `/relatorios/registro-de-frequencia`
- Oráculo: status 200; título `Registro de frequência`; `form#new_attendance_record_report_form` visível; os três campos do perfil preenchidos em `window.state`; nenhum dos dois avisos de contexto em `#flash-messages .alert-danger`

#### CT-03: registro de avaliações numéricas com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre o formulário do registro de avaliações
- **Então** a tela responde 200, é a do relatório e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: `/relatorios/registro-de-avaliacoes`
- Oráculo: status 200; título `Registro de avaliações numéricas`; `form#new_exam_record_report_form` visível; os três campos do perfil preenchidos em `window.state`; nenhum dos dois avisos de contexto em `#flash-messages .alert-danger`

#### CT-04: diário de avaliações com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre a listagem do diário de avaliações
- **Então** a tela responde 200, é a da listagem e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: `/diario-de-avaliacoes`
- Oráculo: status 200; título `Diário de avaliações`; `form#new_filter` visível; os três campos do perfil preenchidos em `window.state`; nenhum dos dois avisos de contexto em `#flash-messages .alert-danger`

#### CT-05: avaliações numéricas com o perfil completo

- **Dado que** o perfil do usuário tem unidade, ano letivo e turma
- **Quando** o usuário abre a listagem de avaliações numéricas
- **Então** a tela responde 200, é a da listagem e nenhum aviso de contexto aparece

**Detalhes Técnicos:**

- Caminho: `/avaliacoes`
- Oráculo: status 200; título `Avaliações numéricas`; `form#new_filter` visível; os três campos do perfil preenchidos em `window.state`; nenhum dos dois avisos de contexto em `#flash-messages .alert-danger`

### Perfil sem unidade (caso do defeito, não verificável na tela)

Com o perfil sem unidade, as cinco telas voltam ao Início com o aviso de unidade em vez de chegar na leitura nula.
O estado não é alcançável pelo navegador com a base de demonstração, e o motivo está na autovalidação; os cinco cenários ficam escritos com `test.fixme()`.

#### CT-06: diário de frequência com o perfil sem unidade

- **Dado que** o perfil do usuário está sem unidade e com turma
- **Quando** o usuário abre o diário de frequência
- **Então** a requisição termina no Início, com o aviso pedindo a unidade no seletor de contexto

**Detalhes Técnicos:**

- Caminho: `/diario-de-frequencia/novo`, com o perfil sem unidade
- Oráculo: título `Início`; `location.pathname` igual a `/`; `#flash-messages .alert-danger` com `É necessário vincular uma unidade ao perfil atual para acessar esse cadastro`
- O redirect é 302 e a navegação segue até o Início, então o status da resposta final é 200
- Não verificado: nenhum caminho de tela grava o perfil sem unidade (ver autovalidação)

#### CT-07: registro de frequência com o perfil sem unidade

- **Dado que** o perfil do usuário está sem unidade e com turma
- **Quando** o usuário abre o formulário do registro de frequência
- **Então** a requisição termina no Início, com o aviso pedindo a unidade no seletor de contexto

**Detalhes Técnicos:**

- Caminho: `/relatorios/registro-de-frequencia`, com o perfil sem unidade
- Oráculo: o mesmo do CT-06
- Não verificado: nenhum caminho de tela grava o perfil sem unidade

#### CT-08: registro de avaliações numéricas com o perfil sem unidade

- **Dado que** o perfil do usuário está sem unidade e com turma
- **Quando** o usuário abre o formulário do registro de avaliações
- **Então** a requisição termina no Início, com o aviso pedindo a unidade no seletor de contexto

**Detalhes Técnicos:**

- Caminho: `/relatorios/registro-de-avaliacoes`, com o perfil sem unidade
- Oráculo: o mesmo do CT-06
- Não verificado: nenhum caminho de tela grava o perfil sem unidade

#### CT-09: diário de avaliações com o perfil sem unidade

- **Dado que** o perfil do usuário está sem unidade e com turma
- **Quando** o usuário abre a listagem do diário de avaliações
- **Então** a requisição termina no Início, com o aviso pedindo a unidade no seletor de contexto

**Detalhes Técnicos:**

- Caminho: `/diario-de-avaliacoes`, com o perfil sem unidade
- Oráculo: o mesmo do CT-06
- Não verificado: nenhum caminho de tela grava o perfil sem unidade

#### CT-10: avaliações numéricas com o perfil sem unidade

- **Dado que** o perfil do usuário está sem unidade e com turma
- **Quando** o usuário abre a listagem de avaliações numéricas
- **Então** a requisição termina no Início, com o aviso pedindo a unidade no seletor de contexto

**Detalhes Técnicos:**

- Caminho: `/avaliacoes`, com o perfil sem unidade
- Oráculo: o mesmo do CT-06
- Não verificado: nenhum caminho de tela grava o perfil sem unidade

### Sem calendário letivo (caso do defeito, não verificável na tela)

#### CT-11: diário de frequência com a unidade e sem calendário letivo

- **Dado que** o perfil do usuário tem unidade e ano letivo, e a unidade não tem calendário letivo para esse ano
- **Quando** o usuário abre o diário de frequência
- **Então** a requisição termina no Início, com o aviso pedindo o calendário letivo da unidade e do ano

**Detalhes Técnicos:**

- Caminho: `/diario-de-frequencia/novo`, com o perfil apontando para uma unidade e um ano sem calendário letivo
- Oráculo: título `Início`; `location.pathname` igual a `/`; `#flash-messages .alert-danger` com `É necessário um calendário letivo para a unidade e o ano do perfil atual para acessar esse cadastro`
- Só o diário de frequência pede o calendário; as outras quatro telas não leem o calendário do contexto
- Não verificado: a lista de anos do seletor sai dos calendários da própria unidade (ver autovalidação)

## Autovalidação do roteiro

Cobertura: 11 cenários para 2 critérios do pedido.
Os critérios da issue são "a tela abre (ou pede a seleção de unidade) em vez de estourar" e "o diário de frequência também pede o calendário quando não há calendário letivo".
O primeiro critério é exercitado por CT-01 a CT-10 (as cinco telas, com o perfil completo e sem unidade) e o segundo por CT-11.
Aderência: os 11 cenários rastreiam até um dos dois critérios, e nenhum deles testa outra coisa.
Navegabilidade: as cinco telas e o Início foram abertos na tela do run antes de virarem spec (CT-01 a CT-05 executáveis; CT-06 a CT-11 dependem de um estado de perfil que a tela não alcança).

| Achado | Decisão | Evidência |
|---|---|---|
| Nenhum caminho de tela deixa o perfil com turma e sem unidade | CT-06 a CT-10 entram como **não verificáveis**, escritos com `test.fixme()`; a lacuna fica declarada aqui e no spec | O seletor de perfil exige unidade para administrador, servidor e professor (`app/forms/current_role_form.rb:12-24`); o estado só aparece quando a unidade some do banco depois de escolhida, porque `User#current_unity` resolve por `Unity.find_by_id` (com `default_scope -> { kept }`) e cai no papel quando não acha (`app/models/user.rb:337-339`, `app/models/unity.rb:35`). Descartar uma unidade da base de demonstração é escrito destrutivo, e as fases seguintes usam o mesmo banco |
| A lista de anos do seletor sai dos calendários da unidade, então todo perfil salvo tem calendário | CT-11 entra como **não verificável**, escrito com `test.fixme()` | `YearsFromUnityFetcher` monta os anos a partir de `SchoolCalendar.by_unity_id` (`app/services/years_from_unity_fetcher.rb:8-10`), e `CurrentProfile#classrooms` limita as turmas à unidade e ao ano escolhidos (`app/services/current_profile.rb:77-87`). O estado sem calendário só aparece quando o calendário é apagado depois da escolha, e o apagamento derruba passos, turmas e eventos junto, e é barrado pelos lançamentos (`app/models/school_calendar.rb:15-20`) |
| O aviso de contexto poderia se confundir com os avisos que a base de demonstração já mostra | O oráculo recorta a lista de `#flash-messages .alert-danger` pelo texto dos dois avisos de contexto, e o controle CT-01 a CT-05 exige a lista vazia | No run, o diário de frequência abre com o aviso da integração com o i-Educar e com o de regra de avaliação ausente, e o registro de frequência com o de regra de avaliação; nenhum deles é do bloco de contexto |
| A tela de exceção do Rails some do oráculo quando o redirect volta 200 | O oráculo dos cenários de defeito combina três sinais: o caminho final `/`, o título `Início` e o texto do aviso | Um 500 renderiza a página de exceção na própria rota, com outro título e sem o aviso |
| Um guard largo demais tiraria as cinco telas de quem tem o perfil completo | CT-01 a CT-05 são o controle, e conferem também os três campos do perfil no cabeçalho, que é a condição dos dois guards | `window.state.current_unity`, `current_school_year` e `current_classroom` chegam preenchidos nas cinco telas do run |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| Perfil com turma apontando para unidade ou calendário apagados | Exige apagar dado da base de demonstração, que as fases seguintes do card usam; é o mesmo estado dos CT-06 a CT-11, cobertos por spec de controller |
| Requisições JSON das mesmas telas (`/avaliacoes/busca`, `/diario-de-avaliacoes/busca`, `/relatorios/registro-de-avaliacoes/turmas`) | São ramos do mesmo guard e não têm tela: o estado que os dispara é o mesmo dos CT-06 a CT-11 |
| `current_school_calendar.number_of_classes` em `avaliations#set_number_of_classes` e nos outros controllers que o leem | Fora do escopo do card, registrado como pendência da fase de implementação |

## Divergências contra o critério de aceite

Nenhuma no que foi verificado.
Com o perfil completo as cinco telas continuam abrindo com a unidade, o ano letivo e a turma, e nenhum aviso de contexto aparece.
O comportamento dos dois guards com o perfil incompleto (voltar ao Início com o aviso) não foi verificado em tela, porque nenhum caminho da tela leva o perfil a esse estado; o que existe hoje é a cobertura de controller, e a conferência em tela fica para o QA de staging, com um perfil de verdade nesse estado.
