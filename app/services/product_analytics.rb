# frozen_string_literal: true

# Eventos de uso do produto enviados ao PostHog pelo servidor.
#
# Desligado por padrão: só envia com `posthog_api_key`, `posthog_host` e `posthog_identity_secret`
# preenchidos no config/secrets.yml do ambiente. `posthog_disabled_events` (lista) desliga eventos
# específicos sem mexer no código.
#
# O evento é montado no request (uuid, hora da ação e propriedades) e enviado por um job na fila
# `low`; o request nunca espera o PostHog nem falha por causa dele.
#
# Chamar só no ramo de sucesso do controller, nunca em callback de model: o mesmo model é salvo pela
# sincronização e pela API, e contaria ações que o usuário não fez.
module ProductAnalytics
  # Alunos e responsáveis não são rastreados; usuário sem perfil atual também fica de fora.
  TRACKED_ACCESS_LEVELS = [
    AccessLevel::ADMINISTRATOR,
    AccessLevel::EMPLOYEE,
    AccessLevel::TEACHER
  ].freeze

  DISTINCT_ID_LENGTH = 32

  # Lista fechada: evento => propriedades aceitas além das comuns. Qualquer outra chave é descartada,
  # para que nunca saia texto digitado, nome, nota ou falta por engano. Só entra o que o request já
  # tem em mãos (ids, datas, tipo, ação), nunca contagem ou dado que exija consulta extra.
  EVENTS = {
    'login_realizado' => %w[metodo],
    'home_acessada' => %w[],
    'modulo_acessado' => %w[modulo tela acao_tela],
    'frequencia_registrada' => %w[turma_id disciplina_id tipo_frequencia data_aula],
    'frequencia_em_lote_registrada' => %w[turma_id disciplina_id tipo_frequencia data_inicial data_final],
    'publicacao_criada' => %w[acao agendada],
    'quadro_de_aulas_salvo' => %w[acao turma_id periodo],
    'plano_de_ensino_salvo' => %w[acao tipo ano],
    'plano_de_aula_salvo' => %w[acao tipo turma_id disciplina_id],
    'registro_de_conteudo_salvo' => %w[acao tipo turma_id disciplina_id data_aula],
    'diario_de_observacao_salvo' => %w[acao turma_id disciplina_id],
    'avaliacao_cadastrada' => %w[acao turma_id disciplina_id multiplas_turmas],
    'notas_lancadas' => %w[tipo acao turma_id disciplina_id etapa],
    'recuperacao_lancada' => %w[tipo acao turma_id disciplina_id],
    'envio_ieducar_solicitado' => %w[tipo_envio etapa],
    'relatorio_emitido' => %w[relatorio tela],
    'mensagem_enviada' => %w[tipo]
  }.freeze

  ORIGINS = { OriginTypes::API_V2 => 'api' }.freeze

  module_function

  # Ponto único de disparo: `ProductAnalytics.track('notas_lancadas', turma_id: 10)`.
  # `user` e `entity` vêm do contexto do request; quem não tem esse contexto (callback do Warden, API)
  # passa os dois explicitamente. Evento fora de EVENTS é erro de programação e levanta ArgumentError
  # mesmo com o envio desligado.
  def track(event, user: User.current, entity: Entity.current, **properties)
    event = event.to_s
    raise ArgumentError, "evento fora do plano de rastreamento: #{event}" unless EVENTS.key?(event)
    return unless enabled?(event)
    return if user.blank? || entity.blank?

    enqueue(event: event, properties: properties, user: user, entity: entity)
  end

  def enqueue(event:, properties:, user:, entity:)
    return unless user.current_access_level.in?(TRACKED_ACCESS_LEVELS)

    ProductAnalyticsWorker.perform_async(build(event: event, properties: properties, user: user, entity: entity))
  rescue StandardError => e
    # Amplo de propósito: falha de analytics (Redis fora, perfil sem papel) não pode derrubar a ação
    # do usuário, que já foi gravada. Chega ao Honeybadger com o nome do evento.
    Rails.logger.error("ProductAnalytics: #{event} não enfileirado: #{e.class}: #{e.message}")
    Honeybadger.notify(e, context: { product_analytics_event: event })
    nil
  end

  def enabled?(event)
    configured? && !disabled_events.include?(event)
  end

  def configured?
    api_key.present? && host.present? && identity_secret.present?
  end

  def api_key
    secret(:posthog_api_key)
  end

  def host
    secret(:posthog_host)&.chomp('/')
  end

  def disabled_events
    value = Rails.application.secrets.posthog_disabled_events
    Array(value.is_a?(String) ? value.split(',') : value).map { |name| name.to_s.strip }.reject(&:blank?)
  end

  # O id de users se repete entre redes (cada rede tem o seu banco), por isso o hash leva a entidade.
  # A chave é dedicada: rotacionar o secret_key_base não pode trocar a identidade de todo mundo.
  def distinct_id(entity, user)
    OpenSSL::HMAC.hexdigest('SHA256', identity_secret, "#{entity.id}:#{user.id}")[0, DISTINCT_ID_LENGTH]
  end

  # Hash só com tipos JSON (chaves string), porque vai como argumento do job para o Redis.
  def build(event:, properties:, user:, entity:)
    allowed = properties.stringify_keys.slice(*EVENTS.fetch(event))
    payload = {
      'event' => event,
      'distinct_id' => distinct_id(entity, user),
      'uuid' => SecureRandom.uuid,
      'timestamp' => Time.current.utc.iso8601(3),
      # O IP que o PostHog vê é o do servidor, não o do usuário: sem geolocalização.
      'properties' => common_properties(user, entity).merge(json_values(allowed), '$geoip_disable' => true)
    }
    payload['properties']['$set'] = person_properties(user, entity) if event == 'login_realizado'
    payload
  end

  def common_properties(user, entity)
    unity = user.current_unity

    {
      'entidade_id' => entity.id,
      'entidade_nome' => entity.name,
      'escola_id' => unity&.id,
      'escola_nome' => unity&.name,
      'perfil_acesso' => user.current_access_level,
      'ano_letivo' => user.current_school_year,
      'origem' => ORIGINS.fetch(Thread.current[:origin_type], 'web')
    }
  end

  def person_properties(user, entity)
    { 'perfil_acesso' => user.current_access_level, 'entidade_id' => entity.id }
  end

  def json_values(properties)
    properties.transform_values { |value| value.respond_to?(:iso8601) ? value.iso8601 : value }
  end

  def identity_secret
    secret(:posthog_identity_secret)
  end

  def secret(name)
    Rails.application.secrets.public_send(name).to_s.strip.presence
  end
end
