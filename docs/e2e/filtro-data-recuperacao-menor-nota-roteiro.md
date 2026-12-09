# Roteiro E2E: filtro de data na listagem do diário de recuperações da menor nota

## Contexto

A listagem do diário de recuperações de avaliações da menor nota
(`/diario-de-recuperacoes-de-avaliacoes-da-menor-nota`) tem o campo "Filtrar data" no cabeçalho do
filtro. O formulário envia a data no formato da tela (`dd/mm/aaaa`) e a listagem recarrega o corpo da
tabela por AJAX, sem trocar a URL da página.

O contrato é o mesmo das listagens irmãs de recuperação: o campo recorta pela data do lançamento, a
mesma da coluna "Data", e uma data inexistente não derruba a requisição. A conversão de `dd/mm/aaaa`
é do tipo `date` da coluna, que devolve `NULL` para data inexistente e faz a listagem voltar vazia,
sem erro.

Oráculo: a requisição que o formulário dispara (nome do filtro e status da resposta) e o estado da
listagem depois dela (tabela `table#resources` e corpo `#resources-tbody` renderizados com o rótulo
de lista vazia). A base de demonstração não tem lançamentos de menor nota, então o corpo da tabela é
o mesmo antes e depois de filtrar: quem separa a busca aceita do erro do servidor é o status da
resposta, não o conteúdo da tabela.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Usuário com turma e disciplina correntes: sem elas a listagem redireciona para a tela inicial por
  `require_current_classroom`/`require_current_teacher`, e o cenário deixa de ser do defeito
- Configuração de avaliação com cálculo aritmético para o perfil administrativo; sem ela o
  controller redireciona para a raiz

## Cenários

### Caso feliz

#### CT-01: filtro de data pela tela responde a lista, sem erro

- **Dado que** a listagem do diário da menor nota abre com a tabela de registros
- **Quando** o usuário digita `13/10/2026` no campo "Filtrar data"
- **Então** a busca do formulário é enviada com `filter[by_recorded_at]=13/10/2026` e responde 200,
  e a listagem continua renderizada

Oráculo: a resposta da busca tem status 200 e carrega o filtro `by_recorded_at` com a data digitada;
`table#resources` e `#resources-tbody` seguem na página. Uma digitação que mandasse a data sem
conversão ao banco devolveria 500 (`PG::DatetimeFieldOverflow`), e um campo com outro nome mandaria
outro filtro: os dois casos reprovam os dois lados do oráculo.

**Detalhes Técnicos:**
- URL da tela: `/diario-de-recuperacoes-de-avaliacoes-da-menor-nota`
- Seletor do campo: `getByPlaceholder('Filtrar data')`
- Digitação: o campo é mascarado (`data-mask="99/99/9999"`) e o `jQuery UI` abre o datepicker no
  foco. Digitar só os dígitos (`13102026`) deixa a máscara montar `13/10/2026`. `fill` não dispara a
  busca: a listagem escuta o `keyup` do campo e refaz a consulta depois de 1 s
- Espera: `waitForResponse` de um GET na listagem com `filter%5Bby_` no query string,
  `timeout: 30000`
- Asserções: `resposta.status() === 200`,
  `new URL(resposta.url()).searchParams.get('filter[by_recorded_at]') === '13/10/2026'`,
  `#resources-tbody` visível com "Nenhum registro encontrado"

### Validações

#### CT-02: data válida na URL é aceita pela listagem e volta no campo

- **Dado que** a listagem aceita o filtro pela URL, como o próprio formulário envia
- **Quando** abre com `filter[by_recorded_at]=13/10/2026`
- **Então** a listagem responde 200 e o campo "Filtrar data" mostra a data recebida

Oráculo: status 200 da navegação, `table#resources` e `#resources-tbody` presentes, e o valor do
campo igual a `13/10/2026`. Um campo com outro nome (`filter[by_created_at]`) devolveria a listagem
sem recorte e abriria vazio, o que reprova a igualdade do valor. Também é o dia maior que 12, o dia
que o PostgreSQL recusa quando recebe a data brasileira sem conversão.

**Detalhes Técnicos:**
- URL: `/diario-de-recuperacoes-de-avaliacoes-da-menor-nota?filter%5Bby_recorded_at%5D=13%2F10%2F2026`
- Asserções: `resposta.status() === 200`, `#resources-tbody` visível com o rótulo de lista vazia,
  `toHaveValue('13/10/2026')` no campo

#### CT-03: data inexistente no filtro não derruba a listagem

- **Dado que** a listagem recebe uma data que não existe no calendário
- **Quando** abre com `filter[by_recorded_at]=31/02/2026`
- **Então** a listagem responde 200, renderiza vazia e o campo preserva a data recusada

Oráculo: status 200, `table#resources` e `#resources-tbody` presentes, e o valor do campo igual a
`31/02/2026`. O datepicker da tela descarta a data inexistente antes de enviar, então a URL é o
caminho do valor inválido; o servidor recebe a mesma requisição nos dois casos.

**Detalhes Técnicos:**
- URL: `/diario-de-recuperacoes-de-avaliacoes-da-menor-nota?filter%5Bby_recorded_at%5D=31%2F02%2F2026`
- Asserções: `resposta.status() === 200`, `#resources-tbody` visível com o rótulo de lista vazia,
  `toHaveValue('31/02/2026')` no campo

## Autovalidação do roteiro

| Critério de aceite | Cenário | Verificação |
|---|---|---|
| Filtrar pela data do campo responde a lista filtrada, sem 500, no formato da tela | CT-01 | Coberto; status e nome do filtro na resposta da busca |
| Data inválida no filtro não derruba a requisição | CT-03 | Coberto; 200 e listagem renderizada |
| Cobertura de spec para o filtro com data vinda da tela | CT-01 | Coberto; a data chega ao filtro `by_recorded_at` |

Achados e decisões:

| Achado | Decisão | Evidência |
|---|---|---|
| O critério fala em "lista filtrada", mas a base de demonstração não tem lançamento de menor nota, e esta fase não cria dado | O recorte por um lançamento existente fica coberto pelos specs do escopo e do filtro da listagem; no E2E o oráculo é "lista renderizada sem erro, com o filtro aplicado" | `avaliation_recovery_lowest_notes` com 0 linhas no banco do tenant; `spec/models/avaliation_recovery_lowest_note_spec.rb`; `spec/controllers/avaliation_recovery_lowest_notes_filter_form_spec.rb` |
| O formulário recusa data inexistente no cliente (regex `dd/mm/aaaa` em `app/assets/javascripts/index.js`) | CT-03 envia o valor inválido pela URL, que é o caminho por onde ele chega ao servidor | `app/assets/javascripts/index.js:6` |

Contadores: 3 cenários, 3 cobertos, 3 verificados na tela, 0 não verificados, 0 critérios sem
cenário.

## Divergências contra o pedido

Nenhuma. A tela filtra pela data do lançamento e devolve lista vazia, sem erro, quando a data não
existe.
