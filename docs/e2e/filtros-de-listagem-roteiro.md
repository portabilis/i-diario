# Roteiro E2E: filtros das listagens

## Contexto

As listagens do i-Diário filtram por um parâmetro genérico de URL, `filter[nome_do_filtro]=valor`.
O `has_scope :filter` de `ApplicationController` pega cada chave do hash e chama o método de mesmo
nome na consulta.
Como o nome vem da URL, `filter[where]=1=0` entrava no `WHERE` e `filter[update_all]` e
`filter[delete_all]` alcançavam os métodos de escrita em massa da relation.

A correção restringe os nomes aceitos aos scopes de consulta: passa o nome com prefixo `by_` e os
quatro que não seguem o prefixo (`page`, `per`, `different_than`, `start_with_description`), desde
que a relation responda por ele.
O nome recusado é ignorado com aviso no log, e a listagem segue com os demais filtros.

Este roteiro exercita a tela em que o defeito foi observado: a listagem de objetivos de
aprendizagem e habilidades (`/objetivos-de-aprendizagem-e-habilidades`).

O oráculo é a própria listagem renderizada: o texto de `#page_entries_info` (que traz o total da
consulta) e os códigos das linhas de `#resources-tbody`.
Uma listagem intacta e uma listagem esvaziada pelo filtro hostil são estados distinguíveis por
esses dois valores, e é o que o spec compara.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL` (`http://demo.localhost:<porta>` neste run).
- Sessão de autenticação já gravada em `spec/e2e/.auth/user.json`, carregada pelo projeto `setup`.
- Base demo com objetivos de aprendizagem cadastrados: 1515 registros no total, 104 com a etapa
  `child_school` (Educação infantil).
  O total não é fixado no spec; ele é lido da listagem sem filtro, e o que se compara é o estado
  antes e depois de cada filtro.

## Cenários

### CT-01: nome de filtro fora dos scopes de consulta é ignorado

- **Dado que** o usuário está na listagem de objetivos de aprendizagem e habilidades
- **Quando** acessa a mesma listagem com `filter[where]=1=0` ou com `filter[by_inexistente]=1`
- **Então** a listagem mostra exatamente o mesmo total e as mesmas linhas da listagem sem filtro

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter%5Bwhere%5D=1%3D0` e
  `/objetivos-de-aprendizagem-e-habilidades?filter%5Bby_inexistente%5D=1`
- Seletores: `#page_entries_info` (total), `#resources-tbody tr td:first-child a` (códigos das linhas)
- Espera: `#paginator` visível antes de ler o estado
- Asserção: o par `{info, códigos}` da URL hostil é igual ao da URL sem filtro
- Contraprova: sem a correção, `where` chega ao `send` e a listagem responde
  `Exibindo 0 à 0 de 0 no total`, e `by_inexistente` derruba a requisição com `NoMethodError`

### CT-02: filtro legítimo pela URL continua filtrando

- **Dado que** o usuário está na listagem sem filtro, com `N` registros
- **Quando** acessa a listagem com `filter[by_step]=child_school`
- **Então** o total cai para um valor maior que zero e menor que `N`, e todas as linhas visíveis
  são da etapa Educação infantil

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter%5Bby_step%5D=child_school`
- Seletores: `#page_entries_info` (total), `#resources-tbody tr td:nth-child(3)` (coluna da etapa)
- Espera: `#paginator` visível antes de ler o estado
- Asserção: `0 < total < total sem filtro` e `every(td:nth-child(3) === 'Educação infantil')`
- Papel no roteiro: é a guarda de regressão da correção, o filtro legítimo não pode passar a ser
  ignorado pela lista de permitidos

### CT-03: nome hostil junto de um filtro legítimo não anula o legítimo

- **Dado que** o usuário acessou a listagem com o filtro legítimo de etapa
- **Quando** a mesma URL traz também `filter[where]=1=0`
- **Então** o resultado é igual ao do filtro legítimo sozinho

**Detalhes Técnicos:**
- URL: `/objetivos-de-aprendizagem-e-habilidades?filter%5Bby_step%5D=child_school&filter%5Bwhere%5D=1%3D0`
- Seletores: `#page_entries_info`, `#resources-tbody tr td:nth-child(3)`
- Espera: `#paginator` visível antes de ler o estado
- Asserção: mesmo total e mesmas etapas do CT-02
- Contraprova: sem a correção, o total cai para zero porque o `where` é aplicado depois do
  `by_step`

### CT-04: filtro legítimo aplicado pela tela continua funcionando

- **Dado que** o usuário está na listagem de objetivos de aprendizagem e habilidades
- **Quando** escolhe "Educação infantil" no select2 da coluna "Filtrar etapa"
- **Então** a listagem é recarregada por AJAX com apenas as linhas daquela etapa

**Detalhes Técnicos:**
- Gatilho: `#s2id_filter_by_step a.select2-choice`
- Opção: `#select2-drop .select2-results li` com o texto `Educação infantil`
- Espera: `#page_entries_info` sai do total sem filtro (a busca é AJAX, com debounce de 1 s no
  `filterable_search_form`)
- Asserção: todas as linhas mostram "Educação infantil" na coluna da etapa
- Papel no roteiro: exercita o caminho real da tela, em que o nome do filtro é montado pelo
  formulário e não pela URL

## Autovalidação do roteiro

Critérios de aceite da issue e a cobertura:

| Critério de aceite | CT que exercita |
| --- | --- |
| `filter[where]=1=0` não altera o resultado da listagem | CT-01, CT-03 |
| Nenhum nome fora da lista de permitidos chega ao `send` | CT-01 (recusa visível na tela; a não execução do `send` é provada pelo spec de controller) |
| Os filtros existentes das listagens continuam passando | CT-02, CT-04 |

Contadores: 3 critérios, 4 CT, nenhum CT sem critério, nenhum critério sem CT.

| Achado | Decisão | Evidência |
| --- | --- | --- |
| Nenhum | - | - |

Navegabilidade: os quatro CT apontam para a mesma tela mapeada na Fase 1
(`/objetivos-de-aprendizagem-e-habilidades`, rota `learning_objectives_and_skills_pt_br`), e o
passo inicial de cada um é um `goto` para a listagem.

## Fora de escopo (não automatizado)

| Cenário | Motivo |
| --- | --- |
| `filter[update_all]` e `filter[delete_all]` pela tela | O run vermelho da prova escreveria na base demo; a recusa desses nomes é coberta por `spec/controllers/application_controller_filter_scope_spec.rb` |
| `page`, `per`, `start_with_description` e `different_than` nas telas de conteúdos e de planos | Os nomes permitidos são cobertos pelo spec unitário de `ApplicationController.filter_scope_allowed?`; navegar até essas telas (select2 remoto e formulários de plano) ficou fora do orçamento desta fase |
| Nomes recusados nas outras 44 listagens que chamam `apply_scopes` | A regra é uma só, no `ApplicationController`; a cobertura de tela é a listagem em que o defeito foi observado |
