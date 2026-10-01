# Roteiro E2E: filtros da listagem de Objetivos de Aprendizagem e Habilidades

## Contexto

Listagem de Objetivos de Aprendizagem e Habilidades (`/objetivos-de-aprendizagem-e-habilidades`), que traz quatro filtros: Código e Descrição (texto livre), Etapa e Série (select2).

O `Select2Input` insere em todo select2 uma opção em branco com `id: 'empty'` (`app/inputs/select2_input.rb:2`).
O bloco `has_scope :filter` (`app/controllers/application_controller.rb:44`) descarta o valor em branco e, desde esta correção, também o literal `empty`.
Antes disso, `'empty'` chegava ao scope (`LearningObjectivesAndSkill.by_step('empty')`) e a listagem voltava zerada.

O caminho de tela tem duas rotas até o servidor, e só uma delas é coberta pela correção:

- **Pela tela, com JavaScript:** ao escolher a linha em branco, o select2 3.x dispara o `change` com `val: 'empty'` no próprio evento e o handler de `app/assets/javascripts/select2.js:37` limpa o campo antes de o formulário ser serializado.
  A requisição sai com `filter[by_step]=` (vazio), e o servidor nunca vê `'empty'`.
  Esse caminho já funcionava antes da correção, e o `CT-01` o trava como comportamento esperado.
- **Por URL ou requisição montada fora da tela:** `filter[by_step]=empty` chega literal ao servidor.
  É o caminho que a correção cobre, e é o que os demais cenários exercem.

> O bug só aparece por URL: quem só navegar pela tela não reproduz o defeito. Isso está registrado como divergência contra o pedido da issue no relatório da fase.

## Pré-requisitos

- Aplicação acessível em `E2E_BASE_URL`, com o host `demo.localhost` (o tenant sai do host).
- Sessão autenticada em `spec/e2e/.auth/user.json`, gravada pelo `after_up` do run.
- Base demo com Objetivos de Aprendizagem e Habilidades em mais de uma etapa.
  Estado observado neste run, usado como referência: 1515 registros no total, 1411 em Ensino fundamental, 104 em Educação infantil, 171 na série 1º ano e 93 com o código `EF01`.

## Cenários

### CT-01: a linha em branco do select2 limpa o filtro pela tela

- **Dado que** o usuário está na listagem sem filtro
- **Quando** escolhe uma etapa no select2 e depois abre o select2 de novo e escolhe a linha em branco
- **Então** a listagem volta sem o filtro de etapa, no mesmo estado do carregamento sem filtro

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades`
- Select2: `#s2id_filter_by_step a.select2-choice` abre, `#select2-drop .select2-results li` lista
- A opção em branco é sempre o primeiro item do dropdown (`Select2Input#insert_empty_element` insere na posição 0); o rótulo dela renderiza como um `<option>` vazio, e por isso não tem texto para casar
- Etapa escolhida: `Educação infantil` (primeiro código da etapa muda de `EF01CI01` para `EI01CG01`, o que distingue a listagem filtrada da completa)
- Seletores de oráculo: `#page_entries_info` (total), `#resources-tbody tr td:nth-child(3)` (etapa de cada linha), `#resources-tbody .no_record_found`
- Assertion: o total volta ao valor do carregamento sem filtro e a primeira linha volta a `EF01CI01`
- Observado: ao escolher a linha em branco, o campo volta ao placeholder `Filtrar etapa` e a requisição sai com `filter[by_step]=`

### CT-02: a listagem ignora o sentinela da opção em branco na URL

- **Dado que** o usuário conhece a URL da listagem
- **Quando** abre a URL com `filter[by_step]=empty`
- **Então** vê a listagem completa, sem aquele filtro

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter[by_step]=empty`
- Oráculo: `#page_entries_info` igual ao da URL sem filtro, ausência de `#resources-tbody .no_record_found`, primeira linha igual à do carregamento sem filtro
- Espera: `await expect(page.locator('#page_entries_info')).toHaveText(baseline)` (auto-retry)
- Este é o cenário que falha sem a correção: o servidor recebe `empty`, filtra por ele e devolve `Exibindo 0 à 0 de 0 no total` com `Nenhum registro encontrado`

### CT-03: o sentinela não descarta os outros filtros enviados junto

- **Dado que** a URL combina a linha em branco com um filtro com valor
- **Quando** o usuário abre a URL
- **Então** o filtro com valor continua sendo aplicado

**Detalhes Técnicos:**
- Séries: compara `?filter[by_grade]=first_year` com `?filter[by_step]=empty&filter[by_grade]=first_year`
- Código: compara `?filter[by_code]=EF01` com `?filter[by_step]=empty&filter[by_code]=EF01`
- Oráculo: `#page_entries_info` igual ao da URL com o filtro sozinho, e ausência de `no_record_found` na URL com o filtro sozinho (garante que a comparação não é vazia, do tipo zero contra zero)
- Observado: ao abrir pela URL, a listagem vem filtrada mas os campos do formulário aparecem vazios (comportamento do `simple_form_for :filter` ao ler os parâmetros, igual antes e depois da correção; anotado para não ser confundido com efeito do card)

### CT-04: um valor sem correspondência continua zerando a listagem

- **Dado que** a URL traz um valor que não existe na coluna
- **Quando** o usuário abre a URL
- **Então** a listagem vem vazia

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter[by_step]=nao_existe`
- Oráculo: texto `no_record_found` visível e `#page_entries_info` contendo `0 no total`
- Contraprova do descarte: garante que o filtro genérico descarta só o sentinela, e não todo valor que não casa

### CT-05: o mesmo vale para o select2 de Série

- **Dado que** o usuário conhece a URL da listagem
- **Quando** abre a URL com `filter[by_grade]=empty`
- **Então** vê a listagem completa, sem o filtro de série

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter[by_grade]=empty`
- Oráculo: `#page_entries_info` igual ao da URL sem filtro e ausência de `no_record_found`
- Segunda tela com select2 da mesma listagem, alimentado por `@grades` (`learning_objectives_and_skills_controller.rb:18`)

## Prova de vermelho

O spec foi rodado contra uma segunda instância da aplicação, na mesma árvore, com a trava do filtro genérico revertida para o estado da base (`application_controller.rb`, `has_scope :filter` só com `present?`). Resultado: **4 de 6 cenários vermelhos** (2 passaram).

| Cenário | Sem a correção | Por quê |
| --- | --- | --- |
| CT-01 | passa | o handler do select2 limpa o campo antes de serializar, então a tela manda `filter[by_step]=` |
| CT-02 | **falha** | esperado `Exibindo 1 à 10 de 1515 no total`, recebido `Exibindo 0 à 0 de 0 no total` |
| CT-03 (série) | **falha** | esperado `171 no total`, recebido `0 no total` |
| CT-03 (código) | **falha** | esperado `93 no total`, recebido `0 no total` |
| CT-04 | passa | contraprova: um valor sem correspondência continua zerando a listagem, com ou sem a correção |
| CT-05 | **falha** | esperado `1515 no total`, recebido `0 no total` |

O `CT-01` e o `CT-04` passarem nos dois estados é o esperado e é o que mostra que o spec mede o conserto, e não a tela em geral: só os cenários que mandam o sentinela ao servidor ficam vermelhos sem ele.
Depois de restaurar a trava, os mesmos 6 cenários voltam verdes.

## Autovalidação do roteiro

Cobertura e aderência: 5 cenários para 1 critério de aceite (escolher a linha em branco devolve a listagem sem aquele filtro), exercitado pelos dois caminhos que chegam ao servidor (tela e URL) e por dois filtros da tela (Etapa e Série).

| Cenário | Critério | Tela | Passo inicial |
| --- | --- | --- | --- |
| CT-01 | Escolher a linha em branco devolve a listagem sem o filtro | Listagem de Objetivos de Aprendizagem e Habilidades | abrir `/objetivos-de-aprendizagem-e-habilidades` |
| CT-02 | O mesmo, pelo caminho em que o `empty` chega ao servidor | idem | abrir a URL com `filter[by_step]=empty` |
| CT-03 | O descarte do sentinela não pode levar junto um filtro com valor | idem | abrir as duas URLs e comparar |
| CT-04 | O descarte é do sentinela, não de qualquer valor | idem | abrir a URL com `filter[by_step]=nao_existe` |
| CT-05 | O mesmo vale para o outro select2 da tela | idem | abrir a URL com `filter[by_grade]=empty` |

Contadores: 5 cenários escritos, 0 critérios sem cenário, 0 cenários sem critério, 0 cenários sem tela ou sem passo inicial.

| Achado | Decisão | Evidência |
| --- | --- | --- |
| O critério citado na issue ("escolher a linha em branco") tem dois entendimentos: escolher no dropdown e abrir a URL com o literal | Manter os dois: `CT-01` para o dropdown e `CT-02` para a URL, porque o código trata os dois caminhos de forma diferente (`select2.js:37` limpa o campo antes de serializar; o servidor só vê o literal no caminho da URL) | `app/assets/javascripts/select2.js:37`, `app/controllers/application_controller.rb:45` |
| O caminho do dropdown já funcionava antes da correção | Mantido como `CT-01` (trava o comportamento que a issue descreve como esperado) e declarado como não sensível à correção, para o cenário não ser contado como prova do conserto | Requisição observada saindo com `filter[by_step]=` |
| Registro sem correspondência (`nao_existe`) também zera a listagem | Virou `CT-04`, contraprova do descarte | Resultado observado: `Exibindo 0 à 0 de 0 no total` |

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| As outras telas com select2 (Calendários Letivos, Quadro de Aulas, Justificativas de Falta, Usuários, entre outras) | O filtro genérico vale para todas, mas cada uma depende de dado próprio; o alcance do descarte está coberto pelo spec de controller `spec/controllers/learning_objectives_and_skills_empty_filter_spec.rb` e pela suíte de `spec/controllers` |
| Select2 cujo filtro é enviado como `search[...]` em vez de `filter[...]` | Não passa pelo `has_scope :filter` e é assunto de outra issue |
| Abrir a URL com o filtro e conferir o campo preenchido no formulário | O formulário não repõe o valor a partir da URL hoje, igual antes e depois da correção |
