# frozen_string_literal: true

# Entrega a um destino (ProductAnalytics::Destination) um evento montado por ProductAnalytics.track. Cada
# destino tem o seu job, com o mesmo evento: a falha de um não reenvia ao outro. O job sem destino nos
# argumentos é do PostHog.
#
# Não toca banco de rede: o evento chega pronto, então não há using_connection. A chave e o host vêm
# do secrets.yml na hora do envio, nunca dos argumentos, que ficam visíveis no Redis e no painel do
# Sidekiq.
#
# Resposta fora de 2xx ou erro de rede levanta e o Sidekiq reexecuta com o mesmo uuid. Vale também para
# a recusa por configuração (chave ou host errados): o evento é entregue se a configuração for
# corrigida dentro da janela de tentativas. A reexecução pode entregar duas vezes ao mesmo destino (o
# timeout de leitura não diz se o corpo chegou), e a deduplicação por uuid do PostHog é de melhor
# esforço: a cópia pode ficar. Sem trava de unicidade: o job é um evento para um destino, e o mesmo
# evento vai em jobs diferentes, um por destino.
#
# Cada tentativa deixa uma linha `ProductAnalytics: entrega` no log, com o resultado, o destino, o evento,
# o uuid e o código da resposta: a contagem de uuid entregues por destino sai dela. Acima da cota do
# projeto o PostHog responde 200 e descarta o evento, e a linha diz entregue.
class ProductAnalyticsWorker
  include Sidekiq::Worker

  # O agrupamento no Honeybadger é pelo destino e pelo motivo, nunca pelo evento, pelo uuid ou pela
  # resposta: numa pane de um destino todos os eventos descartados caem na mesma falha
  # (config/initializers/honeybadger.rb).
  class DeliveryError < StandardError
    REASONS = %w[indisponivel recusado configuracao].freeze

    attr_reader :reason, :destination

    def initialize(message, reason:, destination:)
      raise ArgumentError, "motivo desconhecido: #{reason}" unless REASONS.include?(reason)

      super(message)
      @reason = reason
      @destination = destination
    end

    # O destino padrão agrupa sem o nome dele
    def honeybadger_fingerprint
      return "product_analytics/entrega/#{reason}" if destination.default?

      "product_analytics/entrega/#{destination.name}/#{reason}"
    end
  end

  # Timeout, conexão recusada ou derrubada, DNS, TLS e resposta HTTP malformada: o destino não respondeu.
  NETWORK_ERRORS = [
    Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError,
    Net::ProtocolError, Net::HTTPBadResponse
  ].freeze

  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 5
  RESPONSE_EXCERPT_LENGTH = 200

  # O evento perde valor com o tempo: com o intervalo padrão do Sidekiq, 8 tentativas cobrem pouco mais de
  # uma hora de destino fora do ar, e depois o evento é descartado para aquele destino. Com o limiar do
  # Honeybadger em 8 (config/initializers/honeybadger.rb), cada evento é notificado uma vez, na última
  # tentativa, e as notificações do mesmo motivo se agrupam numa falha só (DeliveryError#honeybadger_fingerprint).
  sidekiq_options queue: :low, retry: 8, dead: false

  def perform(event, destination_name = ProductAnalytics::Destination::DEFAULT)
    destination = ProductAnalytics::Destination.fetch(destination_name)

    # Também o evento desligado depois de enfileirado, ou que o destino não recebe
    unless destination.enabled?(event['event'])
      log_delivery('descartado', event: event, destination: destination, reason: 'desligado')
      return
    end

    response = deliver(event, destination)
    refuse(response, event, destination) unless response.is_a?(Net::HTTPSuccess)

    log_delivery('entregue', event: event, destination: destination, code: response.code)
  end

  private

  # 5xx é o destino fora do ar, como o erro de rede; o resto (chave, corpo) é recusa
  def refuse(response, event, destination)
    fail_delivery(
      "#{destination.label} respondeu #{response.code} ao evento #{event['event']}: " \
      "#{excerpt(response.body, destination)}",
      event: event, destination: destination,
      reason: response.is_a?(Net::HTTPServerError) ? 'indisponivel' : 'recusado', code: response.code
    )
  end

  def deliver(event, destination)
    post_batch([event], destination)
  rescue *NETWORK_ERRORS => e
    fail_delivery(
      "#{destination.label} inacessível ao evento #{event['event']}: #{e.class}: #{e.message}",
      event: event, destination: destination, reason: 'indisponivel'
    )
  end

  def post_batch(events, destination)
    uri = batch_uri(events.first, destination)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = OPEN_TIMEOUT
    http.read_timeout = READ_TIMEOUT

    http.post(
      uri.request_uri,
      JSON.generate(api_key: destination.api_key, batch: events),
      'Content-Type' => 'application/json'
    )
  end

  # Host sem http:// ou https:// vira uma URI sem host nem porta, e o erro do Net::HTTP não diria a
  # causa: a mensagem aponta a chave a corrigir.
  def batch_uri(event, destination)
    URI.parse("#{destination.host}/batch/").tap do |uri|
      unless uri.is_a?(URI::HTTP)
        fail_delivery("#{destination.setting(:host)} precisa começar com http:// ou https://",
                      event: event, destination: destination, reason: 'configuracao')
      end
    end
  end

  def fail_delivery(message, event:, destination:, reason:, code: nil)
    log_delivery('falha', event: event, destination: destination, code: code, reason: reason)

    raise DeliveryError.new(message, reason: reason, destination: destination)
  end

  # Uma linha por tentativa, com as chaves sempre na mesma ordem e `-` no valor que não se aplica. Sem
  # distinct_id e sem propriedades: dado de usuário não vai para o log.
  def log_delivery(result, event:, destination:, code: nil, reason: nil)
    line = "ProductAnalytics: entrega resultado=#{result} destino=#{destination.name} evento=#{event['event']} " \
           "uuid=#{event['uuid']} codigo=#{code || '-'} motivo=#{reason || '-'}"

    result == 'falha' ? logger.warn(line) : logger.info(line)
  end

  # O começo do corpo diz por que o destino recusou. A chave do projeto nunca vai para log ou alerta.
  def excerpt(body, destination)
    body.to_s.scrub.gsub(destination.api_key.to_s, '[chave]')[0, RESPONSE_EXCERPT_LENGTH]
  end
end
