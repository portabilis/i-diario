# frozen_string_literal: true

module ProductAnalytics
  # Serviço que recebe os eventos pelo `POST /batch/`, com o corpo `{api_key, batch: [...]}`.
  #
  # Cada destino tem as próprias chaves no config/secrets.yml, com o nome dele na frente:
  # `<nome>_api_key`, `<nome>_host`, `<nome>_enabled` e `<nome>_disabled_events`. Sem a chave ou sem o
  # host o destino fica desligado, e fora do RAILS_ENV production também sem `<nome>_enabled: true`.
  # O id pseudônimo do usuário (`posthog_identity_secret`) e o `ambiente` (`posthog_environment`) são
  # do evento, e não do destino: todos os destinos recebem o mesmo corpo.
  class Destination
    # Destino padrão: o job dele não leva o nome do destino nos argumentos, e o job sem destino é dele.
    DEFAULT = 'posthog'

    attr_reader :name, :label

    def self.all
      ALL.values
    end

    def self.fetch(name)
      ALL.fetch(name)
    end

    def self.enabled_for(event)
      all.select { |destination| destination.enabled?(event) }
    end

    def initialize(name:, label:)
      @name = name
      @label = label
    end

    def default?
      name == DEFAULT
    end

    def enabled?(event)
      accepts?(event) && configured? && !disabled_events.include?(event)
    end

    # Evento fora de EVENT_DESTINATIONS vai a todos os destinos
    def accepts?(event)
      EVENT_DESTINATIONS.fetch(event) { [name] }.include?(name)
    end

    def configured?
      environment_enabled? && api_key.present? && host.present? && ProductAnalytics.identity_secret.present?
    end

    def api_key
      secret(:api_key)
    end

    def host
      secret(:host)&.chomp('/')
    end

    def disabled_events
      value = Rails.application.secrets.public_send(setting(:disabled_events))
      Array(value.is_a?(String) ? value.split(',') : value).map { |event| event.to_s.strip }.reject(&:blank?)
    end

    def setting(key)
      "#{name}_#{key}"
    end

    def job_arguments(event)
      default? ? [event] : [event, name]
    end

    private

    # Produção e homologação mandam para o mesmo projeto: fora de produção só envia quem liga de propósito
    def environment_enabled?
      Rails.env.production? || Rails.application.secrets.public_send(setting(:enabled)).to_s.strip == 'true'
    end

    def secret(key)
      Rails.application.secrets.public_send(setting(key)).to_s.strip.presence
    end

    ALL = {
      'posthog' => new(name: 'posthog', label: 'PostHog'),
      'metrics' => new(name: 'metrics', label: 'Metrics')
    }.freeze
  end
end
