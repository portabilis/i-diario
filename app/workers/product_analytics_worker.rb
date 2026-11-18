# frozen_string_literal: true

# Entrega ao PostHog um evento montado por ProductAnalytics.track.
#
# Não toca banco de rede: o evento chega pronto, então não há using_connection. A chave e o host vêm
# do secrets.yml na hora do envio, nunca dos argumentos, que ficam visíveis no Redis e no painel do
# Sidekiq.
#
# Resposta fora de 2xx ou erro de rede levanta e o Sidekiq reexecuta com o mesmo uuid, que o PostHog
# usa para descartar a cópia. Sem trava de unicidade: cada evento tem uuid próprio.
class ProductAnalyticsWorker
  include Sidekiq::Worker

  class DeliveryError < StandardError; end

  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 5

  # O evento perde valor com o tempo: com o intervalo padrão do Sidekiq, 8 tentativas cobrem pouco mais de
  # uma hora de PostHog fora do ar, e depois o evento é descartado. Com o limiar do Honeybadger
  # em 8 (config/initializers/honeybadger.rb), o alerta sai uma vez por evento, na última tentativa.
  sidekiq_options queue: :low, retry: 8, dead: false

  def perform(event)
    unless ProductAnalytics.configured?
      logger.info("ProductAnalytics: #{event['event']} descartado, envio desligado")
      return
    end

    response = post_batch([event])
    logger.info("ProductAnalytics: PostHog respondeu #{response.code} ao evento #{event['event']}")

    return if response.is_a?(Net::HTTPSuccess)

    raise DeliveryError, "PostHog respondeu #{response.code} ao evento #{event['event']}"
  end

  private

  def post_batch(events)
    uri = URI.parse("#{ProductAnalytics.host}/batch/")
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = OPEN_TIMEOUT
    http.read_timeout = READ_TIMEOUT

    http.post(
      uri.request_uri,
      JSON.generate(api_key: ProductAnalytics.api_key, batch: events),
      'Content-Type' => 'application/json'
    )
  end
end
