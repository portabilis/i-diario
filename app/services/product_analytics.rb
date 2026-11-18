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
# sincronização, e no callback não dá para saber quem agiu.
module ProductAnalytics
  # Alunos e responsáveis não são rastreados; usuário sem perfil atual também fica de fora.
  TRACKED_ACCESS_LEVELS = [
    AccessLevel::ADMINISTRATOR,
    AccessLevel::EMPLOYEE,
    AccessLevel::TEACHER
  ].freeze

  DISTINCT_ID_LENGTH = 32

  # Lista fechada: evento => propriedades aceitas além das comuns. Qualquer outra chave é descartada,
  # para que nunca saia texto digitado, nome de pessoa, nota ou falta por engano. Só entra o que o
  # request já tem em mãos (ids, datas, tipo, ação), nunca contagem ou dado que exija consulta extra.
  #
  # Evento sem ponto de disparo neste repositório é emitido por código carregado pelo Gemfile.plugins:
  # tirá-lo da lista faz o disparo de lá levantar ArgumentError depois de o registro ter sido gravado.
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
    'relatorio_emitido' => %w[relatorio tela],
    'mensagem_enviada' => %w[tipo]
  }.freeze

  ORIGINS = { OriginTypes::API_V2 => 'api' }.freeze

  module_function

  # Ponto único de disparo: `ProductAnalytics.track('notas_lancadas', turma_id: 10)`.
  # `user` e `entity` vêm do contexto do request; o callback do Warden passa os dois e a API passa o
  # usuário de quem lançou (o `current_user` dela pode ser o usuário de fallback). `unity` e
  # `school_year` são a escola e o ano do registro gravado, para quem dispara fora do perfil atual do
  # usuário (a API). Evento fora de EVENTS é erro de programação e levanta ArgumentError mesmo com o
  # envio desligado.
  def track(event, user: User.current, entity: Entity.current, unity: nil, school_year: nil, **properties)
    event = event.to_s
    raise ArgumentError, "evento fora do plano de rastreamento: #{event}" unless EVENTS.key?(event)
    return unless enabled?(event)
    return if user.blank? || entity.blank?

    enqueue(
      Payload.new(
        event: event, properties: properties, user: user, entity: entity, unity: unity, school_year: school_year
      )
    )
  end

  def enqueue(payload)
    return unless payload.user.current_access_level.in?(TRACKED_ACCESS_LEVELS)

    ProductAnalyticsWorker.perform_async(payload.build)
  rescue StandardError => e
    # Amplo de propósito: falha de analytics (Redis fora, perfil sem papel) não pode derrubar a ação
    # do usuário, que já foi gravada. Chega ao Honeybadger com o nome do evento.
    Rails.logger.error(
      "ProductAnalytics: #{payload.event} não enfileirado (rede #{payload.entity.id}, usuário " \
      "#{payload.user.id}): #{e.class}: #{e.message}"
    )
    Honeybadger.notify(e, context: { product_analytics_event: payload.event })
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

  def identity_secret
    secret(:posthog_identity_secret)
  end

  def secret(name)
    Rails.application.secrets.public_send(name).to_s.strip.presence
  end
end
