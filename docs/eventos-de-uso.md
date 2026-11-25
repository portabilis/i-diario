# Eventos de uso (ProductAnalytics)

O servidor registra ações de quem usa o i-Diário (login, abertura de tela, lançamentos, relatórios) e as envia a serviços de analytics de produto.
O código vive em `app/services/product_analytics.rb`, `app/services/product_analytics/` e `app/workers/product_analytics_worker.rb`.

## Como um evento sai

1. O controller chama `ProductAnalytics.track('nome_do_evento', propriedade: valor)` no ramo de sucesso da ação.
2. O serviço escolhe os destinos ligados que recebem aquele evento; sem nenhum, para ali, sem montar nada.
3. O evento é montado uma vez, no request: `uuid`, `timestamp` (hora da ação), `distinct_id` pseudônimo e as propriedades aceitas.
4. Um job `ProductAnalyticsWorker` é enfileirado por destino, na fila `low`, todos com o mesmo evento.
5. Cada job faz `POST <host>/batch/` com `{"api_key": "...", "batch": [evento]}` e tem as próprias tentativas (8, sem fila de mortos).

A falha de um destino não reenvia o evento ao outro: cada destino tem o seu job.
A reexecução usa o mesmo `uuid` e o mesmo `timestamp`, porque eles vêm nos argumentos do job e nunca são gerados dentro dele.

## Destinos

| Destino | Chaves no `config/secrets.yml` | Argumentos do job |
|---|---|---|
| PostHog | `posthog_api_key`, `posthog_host`, `posthog_enabled`, `posthog_disabled_events` | `[evento]` |
| Metrics | `metrics_api_key`, `metrics_host`, `metrics_enabled`, `metrics_disabled_events` | `[evento, "metrics"]` |

O job sem destino nos argumentos é do PostHog.

Um destino está ligado quando tem `<destino>_api_key` e `<destino>_host` preenchidos.
Fora do `RAILS_ENV` production ele também precisa de `<destino>_enabled: true`, porque produção e homologação mandam para o mesmo projeto.
`<destino>_disabled_events` (lista YAML ou texto separado por vírgula) desliga eventos só naquele destino, sem mexer no código.

Duas chaves são do evento, e não do destino, e valem para todos:

- `posthog_identity_secret`: gera o `distinct_id`. Sem ela nenhum destino recebe nada; é o desligamento geral.
- `posthog_environment`: vai em todo evento como a propriedade `ambiente`; sem ela vale o `RAILS_ENV`.

Desligar um destino é tirar a `<destino>_api_key` (ou, fora de produção, o `<destino>_enabled`).
A aplicação e o Sidekiq leem o `secrets.yml` ao subir: qualquer mudança exige reiniciar os dois.
O job já enfileirado para um destino que foi desligado é descartado no Sidekiq, com a linha de log `resultado=descartado`.

As chaves de um destino só entram depois que todos os processos do Sidekiq rodam um worker que conhece aquele destino: o job com o nome de um destino que o worker não conhece falha até esgotar as tentativas.

## Eventos e destinos

A lista de eventos e das propriedades aceitas em cada um é `ProductAnalytics::EVENTS`; qualquer outra propriedade é descartada antes do envio.
Por padrão um evento vai a todos os destinos ligados.
`ProductAnalytics::EVENT_DESTINATIONS` restringe um evento a alguns destinos, pelo código, sem depender de configuração:

| Evento | Destinos |
|---|---|
| `modulo_acessado` | Metrics |

Com o Metrics desligado, `modulo_acessado` não enfileira job nenhum.

## Log de entrega

Cada tentativa de entrega deixa uma linha no log do Sidekiq, com as chaves sempre na mesma ordem:

```
ProductAnalytics: entrega resultado=<resultado> destino=<destino> evento=<evento> uuid=<uuid> codigo=<código HTTP ou -> motivo=<motivo ou ->
```

| `resultado` | Quando | `codigo` | `motivo` |
|---|---|---|---|
| `entregue` | resposta 2xx | código da resposta | `-` |
| `falha` | resposta fora de 2xx, erro de rede ou host inválido; o Sidekiq tenta de novo | código da resposta ou `-` | `indisponivel`, `recusado` ou `configuracao` |
| `descartado` | destino desligado ou evento que o destino não recebe | `-` | `desligado` |

A linha não leva `distinct_id` nem propriedades: dado de usuário não vai para o log.
Contar `resultado=entregue destino=<destino>` por `uuid` dá quantos eventos chegaram a cada destino.

O que a linha não mostra:

- Acima da cota mensal do projeto o PostHog responde `200 {"status":"Ok"}` e descarta o evento: a linha diz `entregue`.
- Um timeout de leitura pode acontecer depois de o destino ter recebido o corpo: a tentativa seguinte entrega o mesmo `uuid` de novo, e o destino recebe duas cópias com uma linha `falha` e uma `entregue`.
  A deduplicação por `uuid` no PostHog é de melhor esforço, então a cópia pode ficar.

## Falhas no Honeybadger

A falha de entrega é notificada uma vez por evento, na última tentativa (`config/initializers/honeybadger.rb`).
O agrupamento é pelo destino e pelo motivo, nunca pelo evento: `product_analytics/entrega/<motivo>` para o PostHog e `product_analytics/entrega/<destino>/<motivo>` para os demais.
A falha ao enfileirar (Redis fora do ar) agrupa em `product_analytics/nao_enfileirado/<classe do erro>`.
