# frozen_string_literal: true

module ProductAnalytics
  # Evento como vai para o job: Hash só com tipos JSON (chaves string), porque é argumento do Sidekiq e
  # fica no Redis.
  #
  # `classroom` é a turma do registro gravado: a escola e o ano do evento são os dela. Sem turma valem
  # a escola e o ano do perfil atual do usuário, que só descrevem a requisição na web: na API o perfil
  # atual é o último escolhido na web, e quem lança pelo aplicativo em outra escola sairia com a
  # escola errada.
  class Payload
    # Além de datas, que saem em ISO 8601. Qualquer outro valor (um model, um Hash de parâmetros) viraria
    # texto no evento e poderia levar nome de pessoa: fica de fora.
    SCALAR_TYPES = [String, Integer, TrueClass, FalseClass, NilClass].freeze

    attr_reader :event, :user, :entity

    def initialize(event:, properties:, user:, entity:, classroom: nil)
      @event = event
      @properties = properties
      @user = user
      @entity = entity
      @classroom = classroom
    end

    def build
      payload = {
        'event' => event,
        'distinct_id' => ProductAnalytics.distinct_id(entity, user),
        'uuid' => SecureRandom.uuid,
        'timestamp' => Time.current.utc.iso8601(3),
        'properties' => properties
      }
      payload['properties']['$set'] = person_properties if event == 'login_realizado'
      payload
    end

    private

    # O IP que o PostHog vê é o do servidor, não o do usuário: sem geolocalização.
    def properties
      event_properties.merge(common_properties, 'ambiente' => ProductAnalytics.environment, '$geoip_disable' => true)
    end

    def common_properties
      unity = @classroom ? @classroom.unity : user.current_unity

      {
        'entidade_id' => entity.id,
        'entidade_nome' => entity.name,
        'escola_id' => unity&.id,
        'escola_nome' => unity&.name,
        'perfil_acesso' => access_level,
        'ano_letivo' => @classroom ? @classroom.year : user.current_school_year,
        'origem' => ORIGINS.fetch(Thread.current[:origin_type], 'web')
      }
    end

    def access_level
      user.current_access_level || NO_ACCESS_LEVEL
    end

    def event_properties
      given = @properties.stringify_keys
      accepted = given.slice(*EVENTS.fetch(event)).select { |_name, value| sendable?(value) }
      warn_dropped(given.keys - accepted.keys)

      accepted.transform_values { |value| value.respond_to?(:iso8601) ? value.iso8601 : value }
    end

    def sendable?(value)
      value.respond_to?(:iso8601) || SCALAR_TYPES.any? { |type| value.is_a?(type) }
    end

    # Só os nomes: o valor descartado pode ser justamente o que não deve ir para o log.
    def warn_dropped(names)
      return if names.empty?

      Rails.logger.warn(
        "ProductAnalytics: #{event} sem #{names.join(', ')} (fora da lista do evento ou de tipo não aceito)"
      )
    end

    # Sem perfil atual o perfil da pessoa fica como está: sem_perfil sobrescreveria o de um login anterior.
    def person_properties
      level = user.current_access_level

      { 'entidade_id' => entity.id }.tap { |person| person['perfil_acesso'] = level if level }
    end
  end
end
