# Roteiro E2E: acompanhamento pedagógico com data inválida no filtro

## Contexto

O acompanhamento pedagógico (`/acompanhamento-pedagogico`) recebe o período do dashboard por dois
parâmetros de data: o filtro da tela (`search[start_date]`/`search[end_date]`, campos de texto livre)
e o parâmetro de topo (`start_date`/`end_date`, que os parciais reenviam como hidden e o modal de
professores usa).

Uma data que não existe no calendário (por exemplo `31/06/2026`) ou texto solto chegava ao cálculo
do período e levantava `Date::Error`, derrubando a tela com 500 em vez de mostrar os percentuais.

O contrato: valor ilegível ou inexistente é ignorado, e o período cai no primeiro e no último dia do
calendário letivo - o mesmo que a tela mostra sem filtro nenhum. Data válida continua recortando o
período.

Oráculo: os valores renderizados de `#search_start_date`, `#search_end_date` e do hidden
`#school_days`, comparados com os da tela aberta sem filtro. Não basta a página abrir: os campos de
data e o total de dias letivos precisam bater com o período padrão, e os gráficos precisam estar
presentes. Uma tela de erro 500 não tem nenhum desses elementos.

## Pré-requisitos

- Aplicação acessível na `E2E_BASE_URL` deste run, com a base de demonstração (`demo.localhost`)
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- Usuário administrador com calendário letivo no ano corrente, o que faz a tela cair no período
  padrão (`current_school_calendar.first_day`/`last_day`) quando o filtro é descartado
- As datas inválidas são enviadas pela URL do próprio formulário: o datepicker da tela descarta o
  texto inválido antes do submit, então a digitação pelo widget não é um caminho determinístico
  para reproduzir o defeito. O servidor recebe exatamente a mesma requisição nos dois casos.

## Cenários

### Caso feliz

#### CT-01: data inexistente no filtro da tela cai no período padrão

- **Dado que** a tela abre com o período padrão do calendário letivo
- **Quando** abre `/acompanhamento-pedagogico` com `search[start_date]=31/06/2026` e
  `search[end_date]=31/06/2026`
- **Então** o dashboard renderiza com os campos de data no período padrão e os gráficos de
  frequências e de registros de conteúdos

Oráculo: `#search_start_date`, `#search_end_date` e `#school_days` idênticos aos da tela sem filtro,
mais `#frequency_chart` e `#content_record_chart` visíveis.
É a linha exata do defeito (`extract_date_range` no calculator).

**Detalhes Técnicos:**
- URL: `/acompanhamento-pedagogico?search%5Bstart_date%5D=31%2F06%2F2026&search%5Bend_date%5D=31%2F06%2F2026`
- Seletores: `#search_start_date`, `#search_end_date`, `#school_days`, `#frequency_chart`,
  `#content_record_chart`
- Espera: `#search_start_date` visível (`toBeVisible`, `timeout: 15000`)
- Asserção: `inputValue()` do par de datas e do hidden igual ao da tela sem filtro; gráficos visíveis

#### CT-02: data inexistente no parâmetro de topo cai no período padrão

- **Dado que** a tela abre com o período padrão do calendário letivo
- **Quando** abre `/acompanhamento-pedagogico?start_date=31/06/2026&end_date=abc`
- **Então** mesmo comportamento do CT-01

Oráculo: idêntico ao CT-01.
Cobre o caminho em que a data vem do parâmetro de topo (o fallback do `index` e o que o modal de
professores reenvia), que estourava no mesmo `try(:to_date)`.

**Detalhes Técnicos:**
- URL: `/acompanhamento-pedagogico?start_date=31%2F06%2F2026&end_date=abc`
- Seletores e asserção: iguais ao CT-01

### Validações

#### CT-03: data válida no filtro continua recortando o período

- **Dado que** a tela abre com o período padrão do calendário letivo
- **Quando** abre com `search[start_date]=01/02/<ano>` e `search[end_date]=28/02/<ano>`
- **Então** os campos mostram exatamente esse período e o total de dias letivos difere do padrão

Oráculo: `#search_start_date` e `#search_end_date` iguais às datas informadas e `#school_days`
diferente do valor da tela sem filtro. Garante que o saneamento não descarta data válida.

**Detalhes Técnicos:**
- URL: `/acompanhamento-pedagogico?search%5Bstart_date%5D=01%2F02%2F<ano>&search%5Bend_date%5D=28%2F02%2F<ano>`
- Ano derivado do período padrão da tela (`<ano>` = último bloco de `#search_start_date`)
- Asserção: campos iguais ao informado e `#school_days` diferente do padrão

### Bordas

#### CT-04: uma data válida e outra inexistente recortam só o lado válido

- **Dado que** a tela abre com o período padrão do calendário letivo
- **Quando** abre com `search[start_date]=01/02/<ano>` (válida) e `search[end_date]=31/06/<ano>`
  (inexistente)
- **Então** o início é a data válida informada e o fim cai no último dia do calendário letivo

Oráculo: `#search_start_date` igual ao início informado e `#search_end_date` igual ao fim padrão.
Cada campo de data é saneado de forma independente, e o defeito antigo estourava no primeiro valor
inválido que aparecesse, não importava o lado.

**Detalhes Técnicos:**
- URL: `/acompanhamento-pedagogico?search%5Bstart_date%5D=01%2F02%2F<ano>&search%5Bend_date%5D=31%2F06%2F<ano>`
- Asserção: `#search_start_date` = `01/02/<ano>`, `#search_end_date` = fim padrão

## Autovalidação do roteiro

Cobertura: o único critério da issue ("com data inválida a tela não pode devolver 500; deve ignorar
o filtro ou validar") é exercitado por CT-01 e CT-02, um por caminho de parâmetro.

| Achado | Decisão | Evidência |
|---|---|---|
| Critério sem CT: modal de professores com data inválida | **Lacuna declarada** - o widget de data descarta o texto inválido antes do submit, então o modal não é alcançável com data inválida pela tela; o caminho do endpoint `teachers` fica coberto pelo spec de controller da própria mudança | `app/assets/javascripts/views/pedagogical_trackings/teacher_detail.js:69-70`; `spec/controllers/pedagogical_trackings_controller_spec.rb` |
| CT sem critério | Nenhum: os quatro CT rastreiam o critério de "data inválida não derruba a tela", CT-03 como guarda contra o saneamento descartar data válida | - |
| CT sem tela ou passo inicial | Nenhum: todos abrem `/acompanhamento-pedagogico`, mapeado em `config/routes.rb` e `app/views/pedagogical_trackings/index.html.erb` | `config/routes.rb:250` |
| Critério com dois entendimentos ("ignorar o filtro ou voltar com a validação") | Decidido pelo que o código faz hoje: **ignorar** e cair no período padrão, comportamento que a tela já tinha para filtro vazio | `spec/controllers/pedagogical_trackings_controller_spec.rb`; commit da branch |
| Divergência contra o pedido | Nenhuma | - |

## Divergências contra o critério de aceite

Nenhuma: com data inválida a tela ignora o filtro, mostra o período padrão do calendário e os
percentuais, sem 500 e sem mensagem de erro.
