# Roteiro E2E: desafio da Cloudflare nas requisições AJAX

## Contexto

Quando a Cloudflare desafia o IP de uma escola, toda requisição AJAX do i-Diário recebe a página
HTML do desafio no lugar do JSON pedido. O `success` de cada chamada assume JSON, então o HTML vira
dado inválido e os selects das telas ficam vazios sem nenhum aviso ao usuário.

O tratamento é central: `app/assets/javascripts/cloudflare_challenge.js` publica
`window.CloudflareChallenge`, detecta a resposta de desafio (header `cf-mitigated: challenge` e, como
fallback, 403/503 em HTML com marca da página de desafio), avisa o usuário em `#flash-messages` e
recarrega a página depois de 1,5 s para que o desafio nativo da Cloudflare apareça.

Dois pontos de interceptação consomem esse módulo:

- o handler global `$(document).ajaxComplete`, registrado em
  `app/assets/javascripts/application.js.erb:21`, cobre jQuery, Backbone, select2 e `jquery_ujs`;
- a instância axios `app/javascript/lib/http.js`, usada pelos seis componentes do seletor de
  contexto (`app/javascript/components/Current*.vue` e `TeacherProfile.vue`).

A detecção é restrita a propósito: o app responde 403 legítimo em HTML vazio
(`head :forbidden`, `app/controllers/individualized_educational_plans_controller.rb:88`) e em JSON
(`app/controllers/users_controller.rb:61`), e nenhum dos dois pode virar recarga. Uma janela de 60 s
guardada no `sessionStorage` impede o laço de recarga quando o desafio continua depois do reload.
Quando o `sessionStorage` não está disponível (ausente ou lançando ao ler ou gravar, como na navegação
privada ou com o armazenamento do site bloqueado), a janela não sobrevive ao reload; nesse caso o
módulo não recarrega e deixa fixo em `#flash-messages` o aviso para o usuário recarregar a página.

O desafio real não se reproduz no ambiente local: quem o injeta é a interceptação de rede do
Playwright, com a mesma assinatura que a Cloudflare usa (status 403, `cf-mitigated: challenge`,
`Content-Type: text/html` e corpo com marca do desafio). O que este roteiro verifica é a reação do
front a essa resposta, não a Cloudflare.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`
- Sessão autenticada de `spec/e2e/.auth/user.json`, de um usuário com perfil de administrador
- Mais de uma unidade e mais de um ano letivo para o perfil, para que a troca de unidade dispare a
  requisição axios de anos letivos
- Uma turma acessível no Diário de observações, para que a tela dispare a requisição jQuery de
  disciplinas na carga (`/disciplinas.json?classroom_id=...`)

## Cenários

### Desafio detectado

A resposta de desafio é injetada uma única vez: depois da recarga a requisição segue para o
servidor, que é o que permite observar o ciclo completo (aviso, recarga, tela utilizável).

#### CT-01: desafio numa requisição axios do seletor de contexto avisa e recarrega a página
- **Dado que** o usuário autenticado está na tela inicial
- **Quando** abre "Alterar perfil", troca a unidade e a resposta de anos letivos volta como desafio
- **Então** aparece em `#flash-messages` o aviso "Verificação de segurança necessária.
  Recarregando a página…" e a página recarrega uma única vez

**Detalhes Técnicos:**
- URL: `/`, seletor `#user-info-selector` (abre o painel), `#current-unity-container .multiselect__select` (abre a lista de unidades), `#current-unity-container .multiselect__option` com o nome da unidade
- Requisição interceptada: `**/current_role/available_school_years*` (axios, `CurrentSchoolYear.vue`)
- Oráculo: texto de `#flash-messages` e o contador de `framenavigated` da moldura principal igual a 1
- Sem o conserto: o select de ano letivo fica vazio (`app/javascript/components/CurrentSchoolYear.vue`)
  e `#flash-messages` nunca recebe o aviso, então o `expect` do texto fica vermelho

#### CT-02: desafio numa requisição jQuery do Diário de observações avisa e recarrega a página
- **Dado que** o usuário abre o formulário de novo Diário de observações, que dispara jQuery AJAX
  na carga
- **Quando** a resposta de disciplinas volta como desafio
- **Então** aparece em `#flash-messages` o aviso de recarga e a página recarrega uma única vez, e a
  requisição seguinte segue para o servidor

**Detalhes Técnicos:**
- URL: `/diario-de-observacoes/novo`
- Requisição interceptada: `**/disciplinas.json*` (`app/assets/javascripts/views/observation_diary_records/form.js:43`)
- Oráculo: texto de `#flash-messages` e o contador de `framenavigated` da moldura principal igual a
  2 (a recarga explícita do roteiro mais a automática do módulo)
- Sem o conserto: o select de disciplinas fica vazio e o `#flash-messages` mostra apenas o erro
  genérico do próprio formulário

#### CT-03: desafio repetido depois da recarga não recarrega de novo (sem laço)
- **Dado que** o usuário abriu o Diário de observações e a primeira resposta de disciplinas foi
  desafio, o que já disparou a recarga
- **Quando** a requisição seguinte, na página recarregada, volta como desafio de novo dentro da
  janela de 60 s
- **Então** aparece o aviso "Verificação de segurança necessária. Recarregue a página para
  continuar." e a página **não** recarrega outra vez

**Detalhes Técnicos:**
- Todas as respostas de `**/disciplinas.json*` são desafio (não só a primeira)
- Oráculo: `#flash-messages` com a mensagem de bloqueio e o contador de `framenavigated` estável em
  2 depois de uma espera maior que o atraso de recarga (1,5 s)
- É o cenário que prova a guarda contra o laço: sem ela, a recarga se repetiria indefinidamente

#### CT-08: sem sessionStorage o desafio só avisa e não recarrega
- **Dado que** o navegador bloqueia o armazenamento do site, de modo que o acesso ao
  `sessionStorage` lança
- **Quando** o usuário abre o Diário de observações e a resposta de disciplinas volta como desafio
- **Então** aparece em `#flash-messages` o aviso "Verificação de segurança necessária. Recarregue a
  página para continuar.", o aviso de recarga não aparece e a página **não** recarrega

**Detalhes Técnicos:**
- `page.addInitScript` troca o getter de `window.sessionStorage` por um que lança `SecurityError`,
  como o Chrome faz com o armazenamento do site bloqueado
- Todas as respostas de `**/disciplinas.json*` são desafio
- Oráculo: `#flash-messages` com a mensagem de bloqueio e o contador de `framenavigated` estável em
  1 (só a recarga explícita do roteiro) depois de uma espera maior que o atraso de recarga (1,5 s)
- Sem o conserto: o módulo trataria a leitura que falhou como "nunca recarregou", recarregaria a
  página e, com o desafio persistente, entraria em laço

### 403 legítimo do app (não pode recarregar)

#### CT-04: 403 em JSON não recarrega e mantém o aviso da própria tela
- **Dado que** o formulário do Diário de observações carrega as disciplinas
- **Quando** a resposta volta como `403` com `Content-Type: application/json` e sem `cf-mitigated`
- **Então** a tela mostra o erro do próprio formulário ("Ocorreu um erro ao buscar as disciplinas da
  turma selecionada.") e a página **não** recarrega

**Detalhes Técnicos:**
- Requisição interceptada: `**/disciplinas.json*` com `{ status: 403, content-type: application/json }`
- Oráculo: texto de `#flash-messages` e o contador de `framenavigated` inalterado em 1
- Reproduz o 403 em JSON do app (`app/controllers/users_controller.rb:61`)

#### CT-05: 403 em HTML vazio não recarrega (borda)
- **Dado que** o formulário do Diário de observações carrega as disciplinas
- **Quando** a resposta volta como `403` com `Content-Type: text/html` e corpo vazio
- **Então** a tela mostra o erro do próprio formulário e a página **não** recarrega

**Detalhes Técnicos:**
- Requisição interceptada: `**/disciplinas.json*` com `{ status: 403, content-type: text/html, body: '' }`
- Oráculo: texto de `#flash-messages` e o contador de `framenavigated` inalterado em 1
- Reproduz o `head :forbidden` do PEI; é o caso que o fallback do módulo precisa deixar de fora

### Sem desafio (não regressão)

#### CT-06: a troca de unidade continua carregando os anos letivos pelo axios
- **Dado que** o usuário autenticado está na tela inicial
- **Quando** troca a unidade no seletor de perfil, sem nenhuma resposta de desafio
- **Então** a requisição de anos letivos responde 200 e a lista do select traz os anos devolvidos
  pela API

**Detalhes Técnicos:**
- URL: `/current_role/available_school_years.json?...` (200)
- Oráculo: status e corpo da resposta, comparados com os itens de
  `#current-school-year-container .multiselect__option`
- Guarda a migração dos componentes para a instância `http`: se ela quebrasse, o select ficaria vazio

#### CT-07: o Diário de observações continua carregando as disciplinas pelo jQuery
- **Dado que** o usuário abre o formulário de novo Diário de observações
- **Quando** a requisição de disciplinas responde normalmente
- **Então** o select de disciplinas fica com uma disciplina carregada

**Detalhes Técnicos:**
- Requisição: `/disciplinas.json?classroom_id=<turma>` (200)
- Oráculo: dado do select2 em `#observation_diary_record_discipline_id` (`select2('data')` com texto
  não vazio)
- O select começa vazio e só recebe opções pelo `success` de
  `app/assets/javascripts/views/observation_diary_records/form.js`, então a disciplina carregada é
  prova de que o caminho jQuery AJAX continua funcionando

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Desafio no mecanismo `fetch()` | O app não tem nenhuma chamada a `fetch()` em `app/javascript` nem em `app/assets/javascripts`; não há tela que exercite o caminho |
| Bloqueio do WAF (403 em HTML sem `cf-mitigated` e sem marca de desafio) | O módulo não trata esse estado: a tela continua sem dado e sem aviso. É decisão de produto antes de virar teste |
| Layout sem o container `#flash-messages` | O container só existe no layout `application`; nas telas com outro layout a recarga acontece sem aviso visível e, sem `sessionStorage`, não há aviso nem recarga. Sem tela estável para ancorar o cenário |
| Desafio num POST em andamento | Depende de submeter um formulário e perder o envio na recarga, o que exige escrita na base; o comportamento (descartar e refazer) está descrito na issue e não tem tela própria |
| Desafio real da Cloudflare | Não se reproduz no ambiente local; a resposta é injetada pela interceptação de rede |

## Autovalidação do roteiro

Contadores: 8 cenários, todos rastreando a um critério do pedido; 2 superfícies de tela mapeadas
(seletor de contexto no cabeçalho do layout `application` e formulário de novo Diário de
observações) mais os 2 pontos de interceptação.

| Verificação | Resultado |
|---|---|
| Cobertura: cada critério da issue tem `CT` | Selects não ficam vazios em silêncio → CT-01, CT-02 (com aviso no lugar do vazio); mensagem clara ao usuário → CT-01, CT-02; recarga após o aviso → CT-01, CT-02; sem laço de reload → CT-03 e, sem `sessionStorage`, CT-08; detecção prioriza `cf-mitigated` e não dispara em 403 legítimo → CT-04, CT-05. Os dois mecanismos AJAX existentes têm um `CT` cada (axios em CT-01, jQuery em CT-02) |
| Aderência: cada `CT` rastreia a um critério | CT-06 e CT-07 são guardas de não regressão do mesmo critério (a correção não pode quebrar o caminho sem desafio); CT-05 é a borda do critério de 403 legítimo |
| Navegabilidade: cada `CT` tem tela e passo inicial | Todos partem de `/` ou de `/diario-de-observacoes/novo`, alcançáveis pelo menu lateral e confirmadas na navegação; o passo inicial de CT-01 é o clique em `#user-info-selector` |

| Achado | Decisão | Evidência |
|---|---|---|
| A issue cita três mecanismos AJAX, mas o app não tem chamada a `fetch()` | Não há `CT` de `fetch`; o caminho não tem tela nem chamador | `git grep -n "fetch(" -- app/javascript app/assets/javascripts` volta vazio |
| O aviso dura 1,5 s antes da recarga, o que torna a asserção do texto sensível a corrida | A asserção do texto vem antes da asserção da recarga, e a recarga é medida pelo evento de navegação, não pela ausência do texto | `app/assets/javascripts/cloudflare_challenge.js` (`RELOAD_DELAY_MS = 1500`) |
| O `sessionStorage` guarda o horário da última recarga e sobrevive ao reload | CT-03 depende disso para exercitar a janela de 60 s; os outros cenários contam com contexto novo por teste, que zera o armazenamento. CT-08 quebra o armazenamento de propósito, antes de qualquer script da página | `app/assets/javascripts/cloudflare_challenge.js` (`RELOAD_GUARD_MS`, `RELOAD_STORAGE_KEY`) |
| O `#flash-messages` recebe outros avisos da aplicação depois da recarga | O oráculo de "recarregou" é o contador de navegação, e o da mensagem é lida antes da recarga; nenhum `CT` afirma que a mensagem sumiu | Navegação: após a recarga, `#flash-messages` mostra o aviso de integração do app |
| O 403 legítimo mostra o erro do próprio formulário, não um aviso novo | CT-04 e CT-05 usam esse texto como oráculo, o que distingue "não recarregou" de "recarregou e voltou" | `app/assets/javascripts/views/observation_diary_records/form.js:59` (`handleFetchDisciplinesError`) |
| A troca de unidade é só estado em memória da Vue enquanto o formulário não é submetido | O roteiro não submete o formulário, então nenhum `CT` escreve na base | `app/javascript/components/ProfileChanger.vue` (o `submit` é do form `#user-role-form`) |
