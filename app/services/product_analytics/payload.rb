# frozen_string_literal: true

module ProductAnalytics
  # Evento como vai para o job: Hash só com tipos JSON (chaves string), porque é argumento do Sidekiq e
  # fica no Redis.
  #
  # `unity` e `school_year` são o contexto do registro gravado. Sem eles valem a escola e o ano do
  # perfil atual do usuário, que só descrevem a requisição na web: na API o perfil atual é o último
  # escolhido na web, e quem lança pelo aplicativo em outra escola sairia com a escola errada.
  class Payload
    attr_reader :event, :user, :entity

    def initialize(event:, properties:, user:, entity:, unity: nil, school_year: nil)
      @event = event
      @properties = properties
      @user = user
      @entity = entity
      @unity = unity
      @school_year = school_year
    end

    def build
      payload = {
        'event' => event,
        'distinct_id' => ProductAnalytics.distinct_id(entity, user),
        'uuid' => SecureRandom.uuid,
        'timestamp' => Time.current.utc.iso8601(3),
        # O IP que o PostHog vê é o do servidor, não o do usuário: sem geolocalização.
        'properties' => common_properties.merge(event_properties, '$geoip_disable' => true)
      }
      payload['properties']['$set'] = person_properties if event == 'login_realizado'
      payload
    end

    private

    def common_properties
      unity = @unity || user.current_unity

      {
        'entidade_id' => entity.id,
        'entidade_nome' => entity.name,
        'escola_id' => unity&.id,
        'escola_nome' => unity&.name,
        'perfil_acesso' => user.current_access_level,
        'ano_letivo' => @school_year || user.current_school_year,
        'origem' => ORIGINS.fetch(Thread.current[:origin_type], 'web')
      }
    end

    def event_properties
      allowed = @properties.stringify_keys.slice(*EVENTS.fetch(event))

      allowed.transform_values { |value| value.respond_to?(:iso8601) ? value.iso8601 : value }
    end

    def person_properties
      { 'perfil_acesso' => user.current_access_level, 'entidade_id' => entity.id }
    end
  end
end
