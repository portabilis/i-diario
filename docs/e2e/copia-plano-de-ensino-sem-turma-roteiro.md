# Roteiro E2E: cópia do plano de ensino no plano de aula por áreas de conhecimento sem turma

## Contexto

O formulário de plano de aula por áreas de conhecimento (`/planos-de-aula-por-areas-de-conhecimento/novo`, view `app/views/knowledge_area_lesson_plans/_form.html.erb`) tem dois links que copiam dados de um plano de ensino para o plano de aula em edição: "Copiar de planos de ensino", no bloco Conteúdos, e o segundo, no bloco Objetivos (`app/views/lesson_plans/_fields.html.erb`).
Cada link chama uma rota JSON da collection (`teaching_plan_contents` e `teaching_plan_objectives`, `config/routes.rb`) com `classroom_id`, `knowledge_area_ids`, `start_date` e `end_date`.

As duas rotas montam o resultado a partir da turma: `KnowledgeAreaTeachingPlanContentsFetcher#base_query` e o equivalente de objetivos chamam `@classroom.unity_id`, e o `StepsFetcher` lê o calendário pela turma.
Quando o pedido chega sem `classroom_id`, ou com um id que não existe, `@classroom` fica nulo e o fetcher estoura `NoMethodError: undefined method 'unity_id' for nil:NilClass`.
O formulário também não validava a turma antes de pedir a cópia: validava datas e áreas de conhecimento (`performAllValidations` em `app/assets/javascripts/views/knowledge_area_lesson_plans/form.js`), e o `$.getJSON` só tinha `.done`, então a recusa do servidor não chegava a aparecer na tela.

O comportamento corrigido tem duas metades:

- o servidor recusa o pedido sem turma válida com `422` e o corpo `{ "error": "É necessário preenchimento da turma para realizar a cópia." }`, sem chamar o fetcher;
- o formulário valida a turma antes de pedir a cópia (mensagem na faixa `#flash-messages`) e mostra a mensagem da recusa do servidor quando ela acontece.

**Oráculo:** a resposta das duas rotas JSON (status e corpo) e o texto que a tela mostra depois do clique (`#flash-messages` e `#lesson_plan_copy_from_teaching_plan_alert`), mais a ausência de requisição à rota de cópia quando o formulário recusa antes de sair.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` do run e sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login).
- O usuário do `.env.e2e` da base demo é administrador com turma no perfil (6º Ano 1 - M, 2026), e a tela de novo plano de aula por áreas de conhecimento abre com a turma já escolhida.
  Como a turma do perfil existe, o campo Turma sai desabilitado (`select2-container-disabled`): o estado "sem turma" do relato não é alcançável por clique nesta sessão.
  Os cenários de tela que precisam dele esvaziam o campo escondido que o formulário envia (`#knowledge_area_lesson_plan_lesson_plan_attributes_classroom_id`), que é exatamente o valor que o `$.getJSON` mandaria: é o estado que o pedido do Honeybadger tinha.
- As datas do formulário vêm preenchidas com o dia corrente, e a área de conhecimento oferecida é a do ano/turma do perfil (Ciências da Natureza).

## Cenários

### Recusa do servidor

#### CT-01: pedido de conteúdos sem turma é recusado com mensagem, não com exceção
- **Dado que** existe sessão autenticada
- **Quando** a rota `teaching_plan_contents` é chamada sem `classroom_id`
- **Então** a resposta é `422` com `{"error": "É necessário preenchimento da turma para realizar a cópia."}`

**Detalhes Técnicos:**
- URL: `/planos-de-aula-por-areas-de-conhecimento/teaching_plan_contents?knowledge_area_ids=1&start_date=<hoje>&end_date=<hoje>`
- Asserção: `response.status()` igual a `422` e `(await response.json()).error` igual à mensagem
- Sem o conserto a resposta é a página de exceção do Rails (`500`), que é o defeito do relato

#### CT-02: pedido de objetivos sem turma é recusado com mensagem
- **Dado que** existe sessão autenticada
- **Quando** a rota `teaching_plan_objectives` é chamada sem `classroom_id`
- **Então** a resposta é `422` com a mesma mensagem

**Detalhes Técnicos:**
- URL: `/planos-de-aula-por-areas-de-conhecimento/teaching_plan_objectives?knowledge_area_ids=1&start_date=<hoje>&end_date=<hoje>`
- Asserção: igual ao CT-01

#### CT-03: turma inexistente é recusada nas duas rotas
- **Dado que** existe sessão autenticada
- **Quando** as duas rotas são chamadas com `classroom_id=2147483647` (o maior `integer` do PostgreSQL, que não existe como turma)
- **Então** as duas respostas são `422` com a mensagem da turma

**Detalhes Técnicos:**
- Mesmas URLs do CT-01 e do CT-02, com `classroom_id=2147483647`
- Asserção: igual ao CT-01, nas duas rotas

### Recusa do formulário

#### CT-04: com a turma vazia, o link de conteúdos avisa e não chama o servidor
- **Dado que** o formulário de novo plano de aula por áreas de conhecimento abre com a turma do perfil
- **Quando** o campo Turma é esvaziado e o link "Copiar de planos de ensino" do bloco Conteúdos é clicado
- **Então** a faixa de avisos mostra "É necessário preenchimento da turma para realizar a cópia." e nenhuma requisição à rota de cópia é feita

**Detalhes Técnicos:**
- Seletores: `#knowledge_area_lesson_plan_lesson_plan_attributes_classroom_id` (campo escondido), `#copy-from-teaching-plan-link`, `#flash-messages`
- Requisições: coletadas com `page.on('request')` filtrando a URL `teaching_plan_contents`
- Asserção: `#flash-messages .alert-danger` com o texto da turma e a lista de requisições vazia
- Sem o conserto o clique dispara o pedido, a resposta é `500` e a tela não mostra nada

#### CT-05: com a turma vazia, o link de objetivos avisa e não chama o servidor
- **Dado que** o formulário abre com a turma do perfil
- **Quando** o campo Turma é esvaziado e o link do bloco Objetivos é clicado
- **Então** a faixa de avisos mostra a mensagem da turma e nenhuma requisição à rota de objetivos é feita

**Detalhes Técnicos:**
- Seletores: `#copy-from-objectives-teaching-plan-link` e os demais do CT-04
- Requisições: filtradas pela URL `teaching_plan_objectives`

### Caminho que continua funcionando

#### CT-06: com turma, área e datas, a cópia é pedida e respondida
- **Dado que** o formulário abre com a turma do perfil
- **Quando** uma área de conhecimento é escolhida e o link de conteúdos é clicado
- **Então** a requisição sai com a turma do formulário, a resposta é `200`, e a tela ou preenche a lista de conteúdos ou mostra o aviso de que não existem registros para a data informada

**Detalhes Técnicos:**
- Área de conhecimento: a primeira opção não vazia de `data-elements` do campo `#knowledge_area_lesson_plan_knowledge_area_ids`, escolhida pelo select2 (`#s2id_..._knowledge_area_ids` e `#select2-drop .select2-results li`)
- Requisição: capturada com `page.waitForResponse` na URL `teaching_plan_contents`
- Asserção: `response.status()` igual a `200` e, na tela, `#lesson_plan_copy_from_teaching_plan_alert` visível **ou** `#contents-list li` com pelo menos um item
- Na base demo a turma do perfil não tem plano de ensino da sua série no ano corrente, então o caminho exercitado é o da resposta vazia com o aviso; a lista preenchida é o mesmo caminho com dado presente

## Autovalidação do roteiro

Critérios de aceite do defeito e cobertura:

| Critério | Cenários |
| --- | --- |
| Requisição sem turma não levanta exceção e devolve recusa tratada com mensagem | CT-01, CT-02 |
| Requisição com turma inexistente idem | CT-03 |
| A tela continua utilizável | CT-04, CT-05, CT-06 |
| Spec cobrindo a ausência de `classroom_id` nas duas actions | coberto no nível de unidade por `spec/controllers/knowledge_area_lesson_plans_teaching_plan_copy_spec.rb`; aqui as duas actions são exercitadas por requisição e pela tela |

Contadores: 4 critérios, 6 cenários, 0 lacunas declaradas, 0 cenários sem critério.

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O estado "turma vazia" não é alcançável por clique: a turma do perfil existe, e o `Select2ClassroomInput` marca o campo como `readonly` quando `user.current_classroom` está preenchido | O cenário esvazia o campo escondido que o formulário envia, que é o valor que o pedido de cópia usa (`$classroom.val()` em `createCopyEventListener`) | `app/inputs/select2_classroom_input.rb:6-11`, `app/assets/javascripts/views/knowledge_area_lesson_plans/form.js` (`validateClassroom` e `createCopyEventListener`) |
| A tela com turma vazia ainda mostra "6º Ano 1 - M" no select2 desabilitado, porque só o campo escondido é esvaziado | Aceito: o oráculo é a mensagem na faixa de avisos e a ausência de requisição, não o rótulo do select2 | mesma evidência acima |
| A cópia com turma válida na base demo devolve lista vazia (não existe plano de ensino da série 1 do 6º ano em 2026 com conteúdos) | O CT-06 aceita os dois desfechos do caminho de sucesso (lista preenchida ou aviso de "não existem registros"), e o oráculo que separa o defeito do conserto é o status `200` da requisição | consulta em `knowledge_area_teaching_plans` do tenant demo do run: nenhum registro com `unity_id=1`, `grade_id=1`, `year=2026` |
