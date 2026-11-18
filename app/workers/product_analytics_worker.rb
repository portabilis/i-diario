# frozen_string_literal: true

# Entrega ao PostHog um evento montado por ProductAnalytics.track.
#
# Não toca banco de rede: o evento chega pronto, então não há using_connection. A chave e o host vêm
# do secrets.yml na hora do envio, nunca dos argumentos, que ficam visíveis no Redis e no painel do
# Sidekiq.
#
# Resposta fora de 2xx ou erro de rede levanta e o Sidekiq reexecuta com o mesmo uuid, que o PostHog
# usa para descartar a cópia. Vale também para a recusa por configuração (chave ou host errados): o
# evento ainda é entregue se a configuração for corrigida dentro da janela de tentativas. Sem trava de
# unicidade: cada evento tem uuid próprio.
class ProductAnalyticsWorker
  include Sidekiq::Worker

  class DeliveryError < StandardError; end

  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 5
  RESPONSE_EXCERPT_LENGTH = 200

  # O evento perde valor com o tempo: com o intervalo padrão do Sidekiq, 8 tentativas cobrem pouco mais de
  # uma hora de PostHog fora do ar, e depois o evento é descartado. Com o limiar do Honeybadger
  # em 8 (config/initializers/honeybadger.rb), o alerta sai uma vez por evento, na última tentativa.
  sidekiq_options queue: :low, retry: 8, dead: false

  def perform(event)
    name = event['event']

    # Também o evento desligado por posthog_disabled_events depois de enfileirado
    unless ProductAnalytics.enabled?(name)
      logger.info("ProductAnalytics: #{name} descartado, envio desligado")
      return
    end

    response = post_batch([event])
    logger.info("ProductAnalytics: PostHog respondeu #{response.code} ao evento #{name}")

    return if response.is_a?(Net::HTTPSuccess)

    raise DeliveryError, "PostHog respondeu #{response.code} ao evento #{name}: #{excerpt(response.body)}"
  end

  private

  def post_batch(events)
    http = Net::HTTP.new(batch_uri.host, batch_uri.port)
    http.use_ssl = batch_uri.scheme == 'https'
    http.open_timeout = OPEN_TIMEOUT
    http.read_timeout = READ_TIMEOUT

    http.post(
      batch_uri.request_uri,
      JSON.generate(api_key: ProductAnalytics.api_key, batch: events),
      'Content-Type' => 'application/json'
    )
  end

  # Host sem http:// ou https:// vira uma URI sem host nem porta, e o erro do Net::HTTP não diria a
  # causa: a mensagem aponta a chave a corrigir.
  def batch_uri
    @batch_uri ||= URI.parse("#{ProductAnalytics.host}/batch/").tap do |uri|
      raise DeliveryError, 'posthog_host precisa começar com http:// ou https://' unless uri.is_a?(URI::HTTP)
    end
  end

  # O começo do corpo diz por que o PostHog recusou. A chave do projeto nunca vai para log ou alerta.
  def excerpt(body)
    body.to_s.scrub.gsub(ProductAnalytics.api_key.to_s, '[chave]')[0, RESPONSE_EXCERPT_LENGTH]
  end
end
