# Roteiro E2E: lista do sino de notificações

## Contexto

O sino do cabeçalho mostra as dez últimas notificações do usuário logado.
A lista é montada no servidor, em toda página, pelo helper `last_system_notifications` (`app/helpers/application_helper.rb`), que delega para `User#latest_system_notifications` (`app/models/user.rb`).
O mesmo método atende o endpoint `GET /system_notifications.json` (`SystemNotificationsController#index`), que devolve a lista em JSON para quem a consome por AJAX.

A consulta que alimenta os dois pontos passou a escolher as dez notificações pelo índice de alvos (`user_id`, `system_notification_id`) de `system_notification_targets`, e a carregar as notificações pela chave primária, em vez de juntar as duas tabelas com `ORDER BY system_notifications.created_at`.
O ganho é de desempenho: o conjunto devolvido e a ordem em que ele aparece não mudam.

O contrato sob teste é esse: o sino mostra as dez notificações mais recentes do usuário, da mais nova para a mais antiga, e o endpoint JSON devolve exatamente a mesma lista, na mesma ordem.
O oráculo é o HTML renderizado do layout (os itens do dropdown existem no DOM mesmo com o dropdown fechado, porque quem o exibe é o `fadeIn` do jQuery) e o corpo do endpoint, comparados entre si e com a idade lida do `<time>` de cada item.

## Pré-requisitos

- Aplicação acessível na URL de `E2E_BASE_URL`, com o banco da base de demonstração
- Sessão autenticada em `spec/e2e/.auth/user.json` (não recriar o login)
- O usuário da sessão precisa ter mais de dez alvos em `system_notification_targets`, senão o limite de dez não é exercitado: na base de demonstração ele tem 23
- O dropdown do sino não é aberto em nenhum cenário: abrir marca as notificações do usuário como lidas, o que muda o estado da base sem ter relação com esta mudança

## Cenários

### Lista do sino

#### CT-01: o sino lista as dez notificações mais recentes, da mais nova para a mais antiga

- **Dado que** o usuário autenticado tem mais de dez notificações dirigidas a ele
- **Quando** abre qualquer página do sistema
- **Então** o sino traz exatamente dez itens, ordenados da notificação mais recente para a mais antiga, cada um com título, tempo, descrição e link

Oráculo: a contagem de itens do dropdown, a idade de cada item lida do `<time>` (precisa crescer de cima para baixo) e o preenchimento de cada item.
A idade é comparada entre os itens, e não com um texto fixo: o rótulo de `distance_of_time_in_words` muda com o tempo.

| Item | O que o cenário exercita |
|---|---|
| "mostra dez itens, e não todos os alvos do usuário" | o limite de dez da consulta |
| "ordena por idade crescente de cima para baixo" | a ordem `created_at DESC` da exibição |
| "cada item sai completo" | o render do layout, sem item pela metade |

**Detalhes Técnicos:**
- URL: `<baseURL>/`
- Seletor: `.ajax-dropdown.notifications .notification-body li`
- Espera: `#left-panel` visível, que indica a página montada com o usuário logado
- Asserções: `toHaveCount(10)`; idades em ordem não decrescente; título, `<time>`, `.msg-body` e `href` não vazios em todos os itens
- O dropdown fica com `display: none`, e os itens existem no DOM do mesmo jeito

#### CT-02: o sino e o endpoint JSON mostram a mesma lista, na mesma ordem

- **Dado que** o usuário está na página inicial
- **Quando** compara os itens do sino com o corpo de `GET /system_notifications.json`
- **Então** os dois trazem os mesmos dez itens, na mesma ordem, com o mesmo título, tempo, descrição e link

Oráculo: igualdade entre a lista renderizada e o corpo JSON, item a item, na ordem.
São os dois pontos que a mudança tocou, e eles precisam concordar: divergir aqui significa que o layout e o endpoint leem conjuntos diferentes.

**Detalhes Técnicos:**
- URL: `<baseURL>/system_notifications.json`, aberta por `page.goto`, como no roteiro do seletor de contexto
- Asserções: status 200, `content-type` de JSON, dez entradas em `system_notifications`, e igualdade de `title`, `distance_in_words`, `description` e `link` com o que a tela renderizou
- A requisição pela API do Playwright (`page.request.get`) fica presa no modo de desenvolvimento do Rails, que serializa o carregamento de classe entre requisições, e estoura o tempo limite do teste: a navegação até a URL é o caminho que responde

#### CT-03: o sino é o mesmo em qualquer página

- **Dado que** o usuário autenticado abre a página inicial
- **Quando** navega para o acompanhamento de infrequências
- **Então** o sino da segunda página traz os mesmos dez itens, na mesma ordem

Oráculo: igualdade entre a lista lida na página inicial e a lida na segunda página.
O sino vive no layout, então toda página passa pelo mesmo helper: a comparação mostra que o caminho quente do layout continua montando a mesma lista fora da página inicial.

**Detalhes Técnicos:**
- URLs: `<baseURL>/` e `<baseURL>/acompanhamento-de-infrequencias`
- Espera: `#left-panel` visível nas duas páginas
- Asserção: as duas listas são iguais, item a item

## Autovalidação do roteiro

- Critérios cobertos: 3 de 3 (a lista renderizada, o endpoint JSON e a montagem em toda página)
- Cenários aderentes: 3 de 3 (cada um rastreia um critério acima)
- Cenários navegáveis: 3 de 3 (todos partem de uma tela mapeada e têm passo inicial executável)

| Achado | Decisão | Evidência |
|---|---|---|
| O cartão não muda o que a tela mostra, só a consulta que escolhe as dez notificações | Os cenários cobrem o conteúdo renderizado e a ordem, e não um antes e depois visual | `app/models/user.rb:180`, `app/helpers/application_helper.rb:11` |
| A ordem visível vem de `SystemNotification.ordered` na segunda consulta, e não da ordem dos alvos | CT-01 cobre a ordem exibida; qual conjunto de dez entra fica no spec de model, que sabe dizer qual notificação fica de fora | `app/models/system_notification.rb:13`, `spec/models/user_spec.rb` |
| Um usuário sem alvos não existe na base de demonstração | Cenário não verificável em tela; o caso está coberto pelo spec de model | `spec/models/user_spec.rb` |
| Abrir o dropdown marcaria as notificações como lidas | Nenhum cenário abre o dropdown; a lista é lida do DOM, onde ela já está renderizada | `app/assets/javascripts/system_notifications.js:13` |

## Prova de que o spec discrimina

A mudança não altera o resultado exibido, então rodar o spec contra o código da base não fica vermelho: as duas versões renderizam a mesma lista.
A prova foi feita por mutação do código do cartão, uma de cada vez, com o arquivo restaurado em seguida:

| Mutação | Resultado |
|---|---|
| `order(system_notification_id: :asc).limit(3)` | 3 exemplos vermelhos: contagem, item completo e igualdade com o endpoint |
| `SystemNotification.where(id: notification_ids).order(created_at: :asc)` | o exemplo da ordem fica vermelho |
| código do cartão, sem mutação | 5 exemplos verdes |

Com `order(system_notification_id: :asc)` e o limite de dez, os cinco exemplos continuam verdes: a segunda consulta reordena por `created_at`, e a diferença fica no conjunto escolhido, que o spec de model fixa.
