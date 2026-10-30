# Roteiro E2E: cópia do plano de ensino no plano de aula por disciplina sem turma ou disciplina

## Contexto

O formulário de plano de aula por disciplina (`/planos-de-aulas-por-disciplina/novo`, view `app/views/discipline_lesson_plans/_form.html.erb`) tem dois links que copiam dados de um plano de ensino para o plano de aula em edição: "Copiar de planos de ensino", no bloco Conteúdos, e o segundo, no bloco Objetivos (`app/views/lesson_plans/_fields.html.erb`).
Cada link chama uma rota JSON da collection (`teaching_plan_contents` e `teaching_plan_objectives`, em `config/routes.rb`) com `classroom_id`, `discipline_id`, `start_date` e `end_date`.

As duas rotas montam o resultado a partir da turma: `DisciplineTeachingPlanContentsFetcher#base_query` e o equivalente de objetivos chamam `@classroom.unity_id`, e o `StepsFetcher` lê o calendário pela turma.
Sem turma o fetcher não tem de onde ler a unidade, e por isso a recusa acontece antes dele, em duas pontas:

- o servidor recusa o pedido sem `classroom_id`, com um id que não existe, ou sem `discipline_id`, com `422` e o corpo `{ "error": "É necessário preenchimento das disciplinas e turmas para realizar a cópia." }`, sem chamar o fetcher (`require_teaching_plan_classroom_and_discipline` em `app/controllers/discipline_lesson_plans_controller.rb`, mensagem em `config/locales/controllers/discipline_lesson_plans.yml`);
- o formulário valida turma e disciplina antes de pedir a cópia (`app/assets/javascripts/views/discipline_lesson_plans/form.js`, mensagem na faixa `#flash-messages`) e não chega a chamar a rota.

**Oráculo:** a resposta das duas rotas JSON (status e corpo) e, na tela, o texto da faixa de avisos (`#flash-messages .alert-danger`), a ausência de requisição à rota de cópia quando o formulário recusa antes de sair, e a lista de conteúdos preenchida depois da cópia bem-sucedida.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run e sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- O usuário da sessão é administrador com turma e disciplina no perfil (6º Ano 1 - M, 2026, Ciências), e o formulário de novo plano de aula por disciplina abre com as duas já escolhidas.
  O campo Turma e o campo Disciplina do formulário são os valores que o `$.getJSON` manda, e os cenários de tela usam esse estado: os dois campos são esvaziados por JavaScript quando o cenário precisa do estado "sem turma" ou "sem disciplina", que não é alcançável por clique.
- As datas do formulário vêm preenchidas com o dia corrente; o cenário de cópia bem-sucedida troca as duas para 15/01/2026, a primeira etapa do calendário de 2026 da unidade, onde a base demo tem plano de ensino da série da turma para Ciências.
- A base demo tem um plano de ensino por disciplina da 1ª série do 6º ano da unidade 1 em 2026 para Ciências, com 5 conteúdos e 14 objetivos na primeira etapa.

## Cenários

### Recusa do servidor

#### CT-01: pedido de conteúdos sem turma é recusado com mensagem, não com exceção
- **Dado que** existe sessão autenticada
- **Quando** a rota `teaching_plan_contents` é chamada com `discipline_id` e sem `classroom_id`
- **Então** a resposta é `422` com `{"error": "É necessário preenchimento das disciplinas e turmas para realizar a cópia."}`

**Detalhes Técnicos:**
- URL: `/planos-de-aulas-por-disciplina/teaching_plan_contents?discipline_id=<disciplina>&start_date=<hoje>&end_date=<hoje>`
- Asserção: `response.status()` igual a `422` e `(await response.json()).error` igual à mensagem
- A página de exceção do Rails (`500`) reprova o cenário

#### CT-02: pedido de objetivos sem turma é recusado com mensagem
- **Dado que** existe sessão autenticada
- **Quando** a rota `teaching_plan_objectives` é chamada com `discipline_id` e sem `classroom_id`
- **Então** a resposta é `422` com a mesma mensagem

**Detalhes Técnicos:**
- URL: `/planos-de-aulas-por-disciplina/teaching_plan_objectives?discipline_id=<disciplina>&start_date=<hoje>&end_date=<hoje>`
- Asserção: igual ao CT-01

#### CT-03: turma inexistente é recusada nas duas rotas
- **Dado que** existe sessão autenticada
- **Quando** as duas rotas são chamadas com `classroom_id=2147483647` (o maior `integer` do PostgreSQL, que não existe como turma) e uma disciplina
- **Então** as duas respostas são `422` com a mensagem

**Detalhes Técnicos:**
- Mesmas URLs do CT-01 e do CT-02, com `classroom_id=2147483647`
- Asserção: igual ao CT-01, nas duas rotas

#### CT-04: disciplina vazia é recusada nas duas rotas
- **Dado que** existe sessão autenticada
- **Quando** as duas rotas são chamadas com uma turma existente e `discipline_id` vazio
- **Então** as duas respostas são `422` com a mensagem

**Detalhes Técnicos:**
- Mesmas URLs do CT-01 e do CT-02, com `classroom_id=<turma da tela>` e `discipline_id` ausente e vazio
- Asserção: igual ao CT-01, nas duas rotas
- Um `200` com lista vazia reprova o cenário: a recusa é o que diz à tela o que faltou

### Recusa do formulário

#### CT-05: com a disciplina vazia, o link de objetivos avisa e não chama o servidor
- **Dado que** o formulário de novo plano de aula por disciplina abre com a turma e a disciplina do perfil
- **Quando** o campo Disciplina é esvaziado e o link do bloco Objetivos é clicado
- **Então** a faixa de avisos mostra "É necessário preenchimento das disciplinas e turmas para realizar a cópia." e nenhuma requisição à rota de cópia é feita

**Detalhes Técnicos:**
- Seletores: `#discipline_lesson_plan_discipline_id` (campo escondido), `#copy-from-objectives-teaching-plan-link`, `#flash-messages .alert-danger`
- Requisições: coletadas com `page.on('request')` filtrando `teaching_plan_objectives`
- Asserção: o texto da faixa igual à mensagem e a lista de requisições vazia
- Um pedido à rota de cópia, ou a faixa de avisos vazia, reprova o cenário

### Caminho que continua funcionando

#### CT-06: com turma, disciplina e datas da primeira etapa, a cópia preenche a lista de conteúdos
- **Dado que** o formulário abre com a turma e a disciplina do perfil
- **Quando** as datas são trocadas para 15/01/2026 e o link de conteúdos é clicado
- **Então** a requisição sai com a turma e a disciplina do formulário, a resposta é `200`, e a lista de conteúdos fica com pelo menos um item

**Detalhes Técnicos:**
- Datas: os campos `#...start_at` e `#...end_at` são preenchidos por JavaScript, porque a máscara do datepicker (`data-mask="99/99/9999"`) descarta o valor escrito no campo
- Requisição: capturada com `page.waitForResponse` na URL `teaching_plan_contents`
- Asserção: `response.status()` igual a `200`, a URL da requisição com `classroom_id` e `discipline_id` do formulário, e `#contents-list li` com pelo menos um item
- A lista é preenchida com os 5 conteúdos do plano de ensino de Ciências da primeira etapa de 2026 da base demo

## Autovalidação do roteiro

Critérios do defeito e cobertura:

| Critério | Cenários |
| --- | --- |
| Requisição de cópia sem turma não levanta exceção e devolve recusa tratada com mensagem | CT-01, CT-02 |
| Requisição com turma inexistente idem | CT-03 |
| Requisição sem disciplina idem | CT-04 |
| A cópia pela tela continua funcionando com turma e disciplina | CT-06 |
| A tela continua utilizável e recusa antes de chamar o servidor | CT-05 |
| Spec de unidade da recusa nas duas actions | fora do E2E: `spec/controllers/discipline_lesson_plans_teaching_plan_copy_spec.rb` |

Contadores: 5 critérios, 6 cenários, 0 lacunas declaradas, 0 cenários sem critério.

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O estado "sem turma" e o "sem disciplina" não são alcançáveis por clique: o formulário abre com os dois preenchidos pelo perfil | Os cenários de tela esvaziam o campo escondido que o formulário envia, que é o valor que o `$.getJSON` manda | `app/assets/javascripts/views/discipline_lesson_plans/form.js` (`$classroom` e `$discipline`, no `click` dos dois links) |
| Os campos de data do formulário descartam o valor escrito: a máscara devolve o valor anterior | O CT-06 preenche as datas por JavaScript e confere o valor lido do campo antes de clicar | campo `#discipline_lesson_plan_lesson_plan_attributes_start_at`, com `data-mask="99/99/9999"`; verificado na navegação |
| Com as datas do dia corrente (30/10/2026) a cópia responde `200` com lista vazia, porque o plano de ensino da base demo é da primeira etapa | O CT-06 usa 15/01/2026, onde a base demo tem os 5 conteúdos; o caminho de lista vazia é o mesmo, com a resposta `200` e o aviso de que não existem registros | `teaching_plans` id 29 (2026, unidade 1, série 1) com `school_term_type_step` 1 |
| A faixa `#flash-messages` acumula avisos de outras ações (a notificação da integração com o i-Educar) | O oráculo é a `.alert-danger` da faixa, e não a faixa inteira | verificado na navegação, depois do clique com a disciplina vazia |
