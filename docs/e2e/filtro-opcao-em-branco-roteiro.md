# Roteiro E2E: opção em branco do select2 nos filtros das listagens

## Contexto

As listagens que filtram por `search[...]` mandam o hash para `Filterable#filter_from_params`
(`app/models/concerns/filterable.rb`), que aplica cada chave como scope do model.
Os filtros de select2 trazem, como primeira opção, uma linha em branco cujo id é o sentinela
`empty` (`Select2Input::EMPTY_ELEMENT_ID`, `app/inputs/select2_input.rb:2`).

O handler global do `select2.js` limpa o campo quando essa linha é escolhida com o mouse, então o
caminho visível não expõe o problema. O caminho exposto é a URL montada à mão: com
`?search[<filtro>]=empty`, o literal chega ao scope como qualquer outro valor e a listagem volta
vazia (`WHERE unity_id = 0`, `WHERE status = 'empty'`), em vez de ignorar aquele filtro.

A correção descarta o sentinela em `Filterable#filter_from_params`, ponto comum a todos os
chamadores. Este roteiro verifica o efeito nas telas: com o sentinela na URL a listagem volta
completa, e um filtro vizinho enviado junto continua valendo.

> Registros de Recuperação Final usa `filter[...]` e passa também pelo `has_scope :filter`
> (`app/controllers/application_controller.rb:44`), que é outro caminho de filtro e ainda não
> tem a guarda do sentinela nesta branch. A tela fica fora deste roteiro; ver "Fora de escopo".

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`
- Sessão autenticada de `spec/e2e/.auth/user.json`, de um usuário com perfil de administrador
  (enxerga todas as unidades no Calendário letivo e a listagem de Usuários)
- Base com mais de uma página de registros nas duas listagens, e com calendários de mais de um ano
  - é o que permite comparar a listagem com e sem o filtro

## Cenários

### Calendário letivo (`/calendarios-letivo`)

O filtro `by_unity_id` é um select2 de unidade. Sem a correção, o sentinela vira `WHERE unity_id = 0`.

#### CT-01: o sentinela da unidade é ignorado e a listagem volta completa
- **Dado que** o usuário abre o Calendário letivo sem filtro e a listagem mostra o total de registros
- **Quando** acessa a mesma tela com `search[by_unity_id]=empty` na URL
- **Então** a listagem continua mostrando o mesmo total, sem "Nenhum registro encontrado"

**Detalhes Técnicos:**
- URL: `/calendarios-letivo?search[by_unity_id]=empty`
- Oráculo: texto de `#page_entries_info` (`Exibindo 1 à 10 de <total> no total`), comparado ao total medido sem filtro
- Sem a correção: `Exibindo 0 à 0 de 0 no total` e `td.no_record_found` presente

#### CT-02: o filtro vizinho enviado junto com o sentinela continua valendo
- **Dado que** o usuário mede o total da listagem filtrada só pelo ano do primeiro registro
- **Quando** acessa a tela com `search[by_unity_id]=empty` e o mesmo `by_year`
- **Então** o total é o do ano, e todas as linhas visíveis são daquele ano

**Detalhes Técnicos:**
- URL: `/calendarios-letivo?search[by_unity_id]=empty&search[by_year]=<ano>`
- Oráculo: `#page_entries_info` (comparado ao total de `?search[by_year]=<ano>`) e a coluna de ano de `#resources-tbody tr`
- Sem a correção: `Exibindo 0 à 0 de 0 no total`

#### CT-03: o filtro normal continua filtrando (não regressão)
- **Dado que** o usuário abre o Calendário letivo sem filtro
- **Quando** acessa a tela só com `search[by_year]=<ano>`, sem o sentinela
- **Então** a listagem traz menos registros que a sem filtro, e todas as linhas são daquele ano

**Detalhes Técnicos:**
- URL: `/calendarios-letivo?search[by_year]=<ano>`
- Oráculo: `#page_entries_info` menor que o total sem filtro e a coluna de ano das linhas
- Distingue o filtro ignorado do filtro aplicado; com ou sem a correção o resultado é o mesmo (guarda de não regressão)

#### CT-04: filtro enviado com valor vazio continua sendo ignorado (borda)
- **Dado que** o usuário abre o Calendário letivo sem filtro
- **Quando** acessa a tela com `search[by_year]=` vazio na URL
- **Então** a listagem continua completa

**Detalhes Técnicos:**
- URL: `/calendarios-letivo?search[by_year]=`
- Oráculo: `#page_entries_info` igual ao total sem filtro
- Guarda o `value.blank?` do método, que já existia antes da correção

#### CT-05: escolher a opção em branco no select2 limpa o campo e não manda o sentinela
- **Dado que** o usuário abre o Calendário letivo
- **Quando** abre o select2 de unidade e escolhe a primeira opção, a linha em branco
- **Então** o campo fica vazio e a URL segue sem `search[by_unity_id]`

**Detalhes Técnicos:**
- Seletores: `#s2id_search_by_unity_id a.select2-choice` (abre), `#select2-drop .select2-results li:first-child` (linha em branco), `#search_by_unity_id` (campo oculto)
- Oráculo: valor do campo oculto vazio e ausência de `by_unity_id` na URL
- Explica por que o caminho exposto é a URL: o handler global da tela limpa o campo. Não distingue o comportamento corrigido do quebrado

### Usuários (`/usuarios`)

O filtro `status` é um select comum (Ativo/Pendente). Sem a correção, o sentinela vira `WHERE status = 'empty'`.

#### CT-06: o sentinela de status é ignorado e a listagem volta completa
- **Dado que** o usuário abre a listagem de Usuários sem filtro e ela mostra o total de registros
- **Quando** acessa a mesma tela com `search[status]=empty` na URL
- **Então** a listagem continua mostrando o mesmo total, sem "Nenhum registro encontrado"

**Detalhes Técnicos:**
- URL: `/usuarios?search[status]=empty`
- Oráculo: texto de `#page_entries_info`, comparado ao total medido sem filtro
- Sem a correção: `Exibindo 0 à 0 de 0 no total`

#### CT-07: o filtro vizinho enviado junto com o sentinela continua valendo
- **Dado que** o usuário abre a listagem de Usuários e lê o e-mail do primeiro registro
- **Quando** acessa a tela com `search[status]=empty` e `search[email]=<e-mail>`
- **Então** volta pelo menos um registro, todos com aquele e-mail, e menos que o total sem filtro

**Detalhes Técnicos:**
- URL: `/usuarios?search[status]=empty&search[email]=<e-mail codificado>`
- Oráculo: coluna de e-mail de `#resources-tbody tr` (o scope `User.email` é `ILIKE`, então o e-mail buscado aparece contido no resultado)
- Sem a correção: nenhuma linha, porque `status = 'empty'` não casa com nada

#### CT-08: o filtro normal continua filtrando (não regressão)
- **Dado que** o usuário abre a listagem de Usuários sem filtro
- **Quando** acessa a tela só com `search[status]=active`, sem o sentinela
- **Então** o total é menor que o da listagem sem filtro e todas as linhas mostram "Ativo"

**Detalhes Técnicos:**
- URL: `/usuarios?search[status]=active`
- Oráculo: `#page_entries_info` e a coluna de status das linhas
- Guarda de não regressão

#### CT-09: filtro com valor vazio é ignorado e o filtro vizinho continua valendo
- **Dado que** o usuário abre a listagem de Usuários e mede o total filtrado só pelo e-mail do primeiro registro
- **Quando** acessa a tela com `search[status]=` vazio junto com aquele `search[email]`
- **Então** o total é o mesmo do filtro só por e-mail

**Detalhes Técnicos:**
- URL: `/usuarios?search[status]=&search[email]=<e-mail codificado>`
- Oráculo: `#page_entries_info`, comparado ao total de `/usuarios?search[email]=<e-mail>`
- Guarda o `value.blank?` do método; o e-mail vizinho precisa estar presente para o request não cair no CT-10

#### CT-10: busca só com valores vazios volta para a tela inicial
- **Dado que** o usuário abre a listagem de Usuários
- **Quando** acessa a tela com `search[status]=` vazio e nenhum outro filtro
- **Então** é redirecionado para a tela inicial

**Detalhes Técnicos:**
- URL: `/usuarios?search[status]=` → 302 para `/` (título "Início")
- Oráculo: URL final na raiz e ausência de `#page_entries_info`
- Comportamento de `valid_search_params?` (`app/controllers/users_controller.rb:174`), que existe antes e depois da correção; está aqui porque um valor vazio isolado nunca chega ao filtro

#### CT-11: o literal `empty` num campo de texto livre deixa de filtrar (comportamento aceito)
- **Dado que** o usuário abre a listagem de Usuários sem filtro
- **Quando** acessa a tela com `search[email]=empty`
- **Então** a listagem volta completa

**Detalhes Técnicos:**
- URL: `/usuarios?search[email]=empty`
- Oráculo: `#page_entries_info` igual ao total sem filtro
- Efeito colateral aceito na correção: quem digita exatamente `empty` num campo livre não filtra por esse texto, a mesma regra que o caminho `filter[...]` já adota. Prende o contrato atual; sem a correção o `ILIKE '%empty%'` devolveria zero registros

## Fora de escopo (não automatizado)

| Cenário | Motivo |
|---|---|
| Registros de Recuperação Final (`/diario-de-recuperacoes-finais?filter[by_classroom_id]=empty`) | O `filter[...]` passa também pelo `has_scope :filter`, outro caminho, que ainda não tem a guarda do sentinela nesta branch. Além disso o usuário do `.env.e2e` não tem registros nessa tela (a listagem já vem vazia sem filtro), então a tela não distingue filtro aplicado de filtro ignorado |
| Unidades, Planos de Ensino e Justificativas de Falta por `search[...]` | Mesmo ponto comum, coberto pelo spec de unidade do concern (`spec/models/concerns/filterable_spec.rb`) e pelos specs de controller; sem tela nova para o E2E distinguir |
| Quadro de Aulas | O sentinela já é descartado no resolver (`app/services/lessons_boards_filter_resolver.rb`), fora do que esta correção altera |
| Texto livre com o literal `empty` voltando a filtrar | É o comportamento atual; mudar isso é decisão de produto, não do defeito |

## Autovalidação do roteiro

Contadores: 11 cenários, todos rastreando a um critério do pedido; 4 telas/pontos de tela mapeados
(Calendário letivo, Usuários, o select2 de unidade e a página de erro de listagem vazia).

| Verificação | Resultado |
|---|---|
| Cobertura: cada critério da issue tem `CT` | `search[<filtro>]=empty` devolve a listagem sem aquele filtro → CT-01, CT-06; filtro vizinho continua valendo → CT-02, CT-07; provar com spec de controller no molde do precedente → CTs de tela (o spec de controller está no diff, em RSpec); conferir se algum scope depende de `empty` como valor legítimo → CT-08, CT-11 (nenhum depende; o efeito colateral é o do campo livre) |
| Aderência: cada `CT` rastreia a um critério | CT-03, CT-04, CT-05, CT-08, CT-09, CT-10 são guardas de não regressão e de borda do mesmo critério, não cenários soltos |
| Navegabilidade: cada `CT` tem tela e passo inicial | Todos partem de `/calendarios-letivo` ou `/usuarios`, ambas alcançáveis pelo menu lateral e confirmadas na navegação |

| Achado | Decisão | Evidência |
|---|---|---|
| O sétimo chamador do concern, Registros de Recuperação Final, usa `filter[...]` e não `search[...]` | Sai do roteiro; o `filter[...]` também passa pelo `has_scope :filter`, outro caminho, fora do que esta correção altera | `app/controllers/final_recovery_diary_records_controller.rb:131-140`, `app/controllers/application_controller.rb:44` |
| O select2 da própria tela limpa o campo ao escolher a linha em branco, então o sentinela não chega pela interação | O caminho exercitado é a URL; a interação entra como CT-05, declarada como não discriminante | Navegação: campo oculto `#search_by_unity_id` fica vazio e a URL segue sem `search[by_unity_id]` |
| Nenhuma enumeração usa `empty` como valor legítimo | O overlay do sentinela vale para os dois campos; nenhum `CT` precisa esperar `empty` sendo aplicado | `app/enumerations/user_status.rb` (`pending`, `active`), `app/models/school_calendar.rb:38` |
| O total das listagens é dado da base, não do código | Os `CT` comparam cada listagem com o sentinela contra a mesma listagem sem filtro, medidos na própria execução, em vez de cravar números | `#page_entries_info` no `beforeEach` de cada bloco |
| Em Usuários, `?search[status]=` sozinho não chega ao filtro: redireciona para a raiz | O valor vazio entra no CT-09 junto com um filtro vizinho presente, e o redirect vira CT-10 | `app/controllers/users_controller.rb:174`, navegação: `/usuarios?search[status]=` termina em `/` |
| O literal `empty` num campo de texto livre deixa de filtrar | Contradiz "texto livre filtra pelo que foi digitado", mas é o comportamento atual e o mesmo já adotado no caminho `filter[...]`; entra como CT-10, explícito | `app/models/concerns/filterable.rb:8`, `app/controllers/application_controller.rb:45` |
