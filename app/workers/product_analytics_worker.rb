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

  # O agrupamento no Honeybadger é pelo motivo, nunca pelo evento, pelo uuid ou pela resposta: numa pane
  # do PostHog todos os eventos descartados caem na mesma falha (config/initializers/honeybadger.rb).
  class DeliveryError < StandardError
    REASONS = %w[indisponivel recusado configuracao].freeze

    attr_reader :reason

    def initialize(message, reason:)
      raise ArgumentError, "motivo desconhecido: #{reason}" unless REASONS.include?(reason)

      super(message)
      @reason = reason
    end

    def honeybadger_fingerprint
      "product_analytics/entrega/#{reason}"
    end
  end

  # Timeout, conexão recusada ou derrubada, DNS, TLS e resposta HTTP malformada: o PostHog não respondeu.
  NETWORK_ERRORS = [
    Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError,
    Net::ProtocolError, Net::HTTPBadResponse
  ].freeze

  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 5
  RESPONSE_EXCERPT_LENGTH = 200

  # O evento perde valor com o tempo: com o intervalo padrão do Sidekiq, 8 tentativas cobrem pouco mais de
  # uma hora de PostHog fora do ar, e depois o evento é descartado. Com o limiar do Honeybadger
  # em 8 (config/initializers/honeybadger.rb), cada evento é notificado uma vez, na última tentativa,
  # e as notificações do mesmo motivo se agrupam numa falha só (DeliveryError#honeybadger_fingerprint).
  sidekiq_options queue: :low, retry: 8, dead: false

  def perform(event)
    name = event['event']

    # Também o evento desligado por posthog_disabled_events depois de enfileirado
    unless ProductAnalytics.enabled?(name)
      logger.info("ProductAnalytics: #{name} descartado, envio desligado")
      return
    end

    response = deliver(event)
    logger.info("ProductAnalytics: PostHog respondeu #{response.code} ao evento #{name}")

    raise_refusal(response, name) unless response.is_a?(Net::HTTPSuccess)
  end

  private

  # 5xx é o PostHog fora do ar, como o erro de rede; o resto (chave, corpo) é recusa
  def raise_refusal(response, name)
    raise DeliveryError.new(
      "PostHog respondeu #{response.code} ao evento #{name}: #{excerpt(response.body)}",
      reason: response.is_a?(Net::HTTPServerError) ? 'indisponivel' : 'recusado'
    )
  end

  def deliver(event)
    post_batch([event])
  rescue *NETWORK_ERRORS => e
    raise DeliveryError.new("PostHog inacessível ao evento #{event['event']}: #{e.class}: #{e.message}",
                            reason: 'indisponivel')
  end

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
      unless uri.is_a?(URI::HTTP)
        raise DeliveryError.new('posthog_host precisa começar com http:// ou https://', reason: 'configuracao')
      end
    end
  end

  # O começo do corpo diz por que o PostHog recusou. A chave do projeto nunca vai para log ou alerta.
  def excerpt(body)
    body.to_s.scrub.gsub(ProductAnalytics.api_key.to_s, '[chave]')[0, RESPONSE_EXCERPT_LENGTH]
  end
end
